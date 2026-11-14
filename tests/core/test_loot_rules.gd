extends "res://tests/TestCase.gd"

const LootRules = preload("res://game/core/LootRules.gd")
const DataStore = preload("res://game/core/DataStore.gd")
const CoreState = preload("res://game/core/CoreState.gd")
const LocalService = preload("res://game/core/LocalService.gd")


func test_deterministic() -> void:
	check(LootRules.roll("cave_chest", ["c", 1, 7], 0) == LootRules.roll("cave_chest", ["c", 1, 7], 0), "same parts, same loot")


func test_grants_come_from_the_tier() -> void:
	var tiers: Dictionary = DataStore.table("loot_tables").tables.cave_chest.tiers
	for i in 50:
		var r := LootRules.roll("cave_chest", ["c", i], 0)
		check(tiers.has(r.tier), "known tier %s" % r.tier)
		for g in r.grants:
			var ok := false
			for e in tiers[r.tier]:
				if e.kind == g.kind and e.id == g.id and g.n >= int(e.min) and g.n <= int(e.max):
					ok = true
			check(ok, "grant %s in its tier" % str(g))


func test_pity_guarantees_the_ninth() -> void:
	# after 8 misses the next roll is at least hiem, whatever the dice say
	for i in 40:
		var r := LootRules.roll("cave_chest", ["pity", i], 8)
		check(LootRules.tier_rank(r.tier) >= LootRules.tier_rank("hiem"), "pity (got %s)" % r.tier)
		check(r.pity == 0, "pity resets")


func test_pity_counts_misses() -> void:
	var seen_miss := false
	for i in 60:
		var r := LootRules.roll("cave_chest", ["m", i], 3)
		if LootRules.tier_rank(r.tier) < LootRules.tier_rank("hiem"):
			seen_miss = true
			check(r.pity == 4, "miss adds one")
		else:
			check(r.pity == 0, "hit resets")
	check(seen_miss, "some misses happen")


func test_events() -> void:
	var r := LootRules.roll("cave_chest", ["e", 1], 2)
	var ev := LootRules.events("cave_chest", r)
	var put := ev.filter(func(e): return e.type == "set")
	check(put.size() == 1 and put[0].path == "profile/pity/cave_chest" and int(put[0].value) == r.pity, "pity written")
	check(ev.filter(func(e): return e.type == "grant").size() == r.grants.size(), "one grant each")


func test_zero_amount_grants_emit_no_event() -> void:
	var result := {"tier": "thuong", "pity": 1, "grants": [
		{"kind": "xu", "id": "", "n": 0}, {"kind": "material", "id": "tre", "n": 2}, {"kind": "xu", "id": "", "n": -3}]}
	var ev := LootRules.events("cave_chest", result)
	var grants := ev.filter(func(e): return e.type == "grant")
	check(grants.size() == 1 and grants[0].id == "tre" and int(grants[0].n) == 2, "only the positive grant survives (%s)" % str(grants))
	check(ev.filter(func(e): return e.type == "set").size() == 1, "the pity write is still there")


func _svc():
	var s = LocalService.new().setup(CoreState.new(), null)
	s.state.set_at("profile/seed", 12345)
	return s


func test_roll_for_is_deterministic_and_advances() -> void:
	var s = _svc()
	var a := LootRules.roll_for(s, "cave_chest", "chest_7")
	var b := LootRules.roll_for(s, "cave_chest", "chest_7")
	check(a.result == b.result and a.events == b.events, "same state, same roll")
	check(a.events.filter(func(e): return e.type == "add" and e.path == "profile/pity/cave_chest_rolls" and int(e.n) == 1).size() == 1, "counts the roll under profile/pity/")
	for e in a.events:
		if e.type == "add" or e.type == "set":
			check(s._valid_path(str(e.path)), "writable %s" % e.path)
	# apply it: the roll counter moves, so the next roll uses other dice
	s.apply(a.events)
	check(int(s.state.get_at("profile/pity/cave_chest_rolls")) == 1, "roll counter written")
	var same := 0
	for i in 12:
		var c := LootRules.roll_for(s, "cave_chest", "chest_7")
		s.apply(c.events)
		if c.result.grants == a.result.grants and c.result.tier == a.result.tier:
			same += 1
	check(same < 12, "later rolls are not all the first roll")
	var differs := false
	for i in 20:
		var o := LootRules.roll_for(_svc(), "cave_chest", "obj_%d" % i)
		if o.result.tier != a.result.tier or o.result.grants != a.result.grants:
			differs = true
	check(differs, "the object id feeds the dice")


func test_roll_for_reads_the_pity_counter() -> void:
	var s = _svc()
	s.state.set_at("profile/pity/cave_chest", 8)
	var r := LootRules.roll_for(s, "cave_chest", "x")
	check(LootRules.tier_rank(r.result.tier) >= LootRules.tier_rank("hiem"), "pity from state forces a hiem (%s)" % r.result.tier)


func test_tier_override() -> void:
	var tiers: Dictionary = DataStore.table("loot_tables").tables.cave_chest.tiers
	for i in 20:
		var s = _svc()
		var r := LootRules.roll_for(s, "cave_chest", "o%d" % i, "thuong")
		check(r.result.tier == "thuong", "override thuong holds (%s)" % r.result.tier)
		for g in r.result.grants:
			var ok := false
			for e in tiers.thuong:
				if e.kind == g.kind and e.id == g.id and g.n >= int(e.min) and g.n <= int(e.max):
					ok = true
			check(ok, "grant %s from the override tier" % str(g))
		check(int(r.result.pity) == 1, "pity counts a low roll")
		var q := LootRules.roll_for(_svc(), "cave_chest", "o%d" % i, "quy")
		check(q.result.tier == "quy" and int(q.result.pity) == 0, "override quy")
	# same state, same roll
	var a := LootRules.roll_for(_svc(), "cave_chest", "z", "tot")
	var b := LootRules.roll_for(_svc(), "cave_chest", "z", "tot")
	check(a.result == b.result and a.events == b.events, "deterministic with an override")


func test_tier_override_pity_raises_never_lowers() -> void:
	var s = _svc()
	s.state.set_at("profile/pity/cave_chest", 8)
	check(LootRules.roll_for(s, "cave_chest", "p", "thuong").result.tier == "hiem", "pity lifts thuong to hiem")
	check(LootRules.roll_for(s, "cave_chest", "p", "tot").result.tier == "hiem", "pity lifts tot to hiem")
	check(LootRules.roll_for(s, "cave_chest", "p", "quy").result.tier == "quy", "pity never lowers quy")
	check(LootRules.roll_for(s, "cave_chest", "p", "hiem").result.tier == "hiem", "hiem stays")
	check(int(LootRules.roll_for(s, "cave_chest", "p", "thuong").result.pity) == 0, "pity resets when lifted")
	check(LootRules.tier_rank(LootRules.roll_for(s, "cave_chest", "p", "nonsense").result.tier) >= LootRules.tier_rank("hiem"), "unknown override is treated as none (pity table roll)")


func test_no_override_is_unchanged() -> void:
	var a := LootRules.roll_for(_svc(), "cave_chest", "chest_7")
	var b := LootRules.roll_for(_svc(), "cave_chest", "chest_7", "")
	check(a.result == b.result and a.events == b.events, "empty override = old behaviour")
