extends RefCounted
# game/core/LootRules.gd: what a chest (or any loot source) gives (spec §4):
# a rarity tier by the weights of assets/data/rarity.json, then each entry of
# that tier in assets/data/loot_tables.json with an amount between min and
# max. Pity: after rarity.pity.after rolls under pity.min_tier the next one is
# at least that tier. Seeded (SeededRng parts), so a server can check it.

const DataStore = preload("res://game/core/DataStore.gd")
const SeededRng = preload("res://game/core/SeededRng.gd")
const Events = preload("res://game/core/Events.gd")


static func tier_rank(tier: String) -> int:
	return DataStore.tier_ids().find(tier)


# tier_override ("" = none): the chest's own tier instead of the rolled one;
# pity can still raise it to min_tier, never lower it.
static func roll(table_id: String, parts: Array, pity: int, tier_override := "") -> Dictionary:
	var table: Dictionary = DataStore.table("loot_tables").get("tables", {}).get(table_id, {})
	var tiers_data: Dictionary = table.get("tiers", {})
	var rarity := DataStore.table("rarity")
	var pity_cfg: Dictionary = rarity.get("pity", {})
	var min_rank := tier_rank(str(pity_cfg.get("min_tier", "hiem")))
	var ids: Array[String] = DataStore.tier_ids()
	var weights: Array = []
	var forced := pity >= int(pity_cfg.get("after", 8))
	for t in rarity.get("tiers", []):
		var rank := ids.find(str(t.id))
		var ok := tiers_data.has(str(t.id)) and (not forced or rank >= min_rank)
		weights.append(float(t.weight) if ok else 0.0)
	var r := SeededRng.rng(["loot", table_id] + parts)
	var tier: String
	if tier_override != "" and ids.has(tier_override):
		tier = tier_override
		if forced and ids.find(tier) < min_rank:
			tier = ids[min_rank]
	else:
		tier = ids[maxi(SeededRng.pick_weighted(r, weights), 0)]
	var grants: Array = []
	for e in tiers_data.get(tier, []):
		grants.append({"kind": str(e.kind), "id": str(e.id), "n": r.randi_range(int(e.min), int(e.max))})
	return {"tier": tier, "grants": grants, "pity": 0 if tier_rank(tier) >= min_rank else pity + 1}


static func events(table_id: String, result: Dictionary) -> Array:
	var out: Array = []
	for g in result.get("grants", []):
		if int(g.n) <= 0:
			continue # a table entry with min 0 max 0 grants nothing
		out.append(Events.grant(str(g.kind), str(g.id), int(g.n)))
	out.append(Events.put("profile/pity/" + table_id, int(result.get("pity", 0))))
	return out


# A roll seeded from the profile: the same state gives the same loot, and the
# events bump a roll counter (profile/pity/<table>_rolls, under the writable
# profile/pity/ prefix) so the next roll of the same object uses other dice.
static func roll_for(svc, table_id: String, object_id: String, tier_override := "") -> Dictionary:
	var pity := int(svc.state.get_at("profile/pity/" + table_id, 0))
	var parts: Array = [svc.state.get_at("profile/seed", 0), object_id, int(svc.state.get_at("profile/pity/" + table_id + "_rolls", 0))]
	var result := roll(table_id, parts, pity, tier_override)
	var ev := events(table_id, result)
	ev.append(Events.add("profile/pity/" + table_id + "_rolls", 1))
	return {"result": result, "events": ev}
