extends "res://tests/TestCase.gd"
# T2 of US-11 (R2-G1): the base_upgrade handler through a real LocalService —
# the happy path, every error code, atomicity and the forged params of E2.
# No Inventory here on purpose: xu then lives at profile/xu where the test can
# see the deduction.

const CoreState = preload("res://game/core/CoreState.gd")
const LocalService = preload("res://game/core/LocalService.gd")
const BaseRules = preload("res://game/core/BaseRules.gd")


# A service on a fresh core, with the xu and materials for level 1 granted
# (minus 1 of each thing when broke = true), today fixed at core day 7.
func _make(broke := false) -> Dictionary:
	var core := CoreState.new()
	var svc = LocalService.new().setup(core, null)
	svc.today = func() -> int: return 7
	var c: Dictionary = BaseRules.cost(1)
	core.set_at("profile/xu", int(c.xu) - (1 if broke else 0))
	for id in c.materials:
		core.set_at("profile/materials/" + str(id), int(c.materials[id]) - (1 if broke else 0))
	return {"svc": svc, "core": core, "cost": c}


func test_registered_on_every_local_service() -> void:
	var s = LocalService.new().setup(CoreState.new(), null)
	check(s.has_action("base_upgrade"), "LocalService.setup() registers base_upgrade (TECH-PLAN-R2 §3-G1)")


func test_happy_path_level_1() -> void:
	var t := _make()
	var r: Dictionary = t.svc.request_now("base_upgrade")
	check(r.ok, "the first upgrade succeeds: %s" % r.error)
	var base = t.core.get_at(BaseRules.PATH, null)
	check(base is Dictionary and int(base.get("level", 0)) == 1, "profile/base = {level: 1}")
	check(int(base.get("built_day", -1)) == 7, "built_day is the core day of the request")
	check(int(t.core.get_at("profile/xu", -1)) == 0, "the xu were spent")
	for id in t.cost.materials:
		check(int(t.core.get_at("profile/materials/" + str(id), -1)) == 0, "material %s was spent" % id)


# The next level always comes from the state, never from params: after level 1
# the same command buys level 2 at level 2's price.
func test_chain_to_level_2() -> void:
	var t := _make()
	t.svc.request_now("base_upgrade")
	var c: Dictionary = BaseRules.cost(2)
	t.core.set_at("profile/xu", int(c.xu))
	for id in c.materials:
		t.core.set_at("profile/materials/" + str(id), int(c.materials[id]))
	var r: Dictionary = t.svc.request_now("base_upgrade")
	check(r.ok, "the second upgrade succeeds: %s" % r.error)
	var base = t.core.get_at(BaseRules.PATH, null)
	check(int(base.get("level", 0)) == 2, "profile/base = {level: 2}")
	check(int(t.core.get_at("profile/xu", -1)) == 0, "level 2's own price was charged")


# AC-11.3: thiếu xu/vật liệu → ok:false, không trừ gì (atomic), and the
# refusal names exactly what is missing.
func test_cannot_afford_names_missing_and_is_atomic() -> void:
	var t := _make()
	var c: Dictionary = t.cost
	t.core.set_at("profile/xu", int(c.xu) - 5) # short on xu
	var first_id := str(c.materials.keys()[0])
	t.core.set_at("profile/materials/" + first_id, 0) # and short on one material
	var r: Dictionary = t.svc.request_now("base_upgrade")
	check(not r.ok, "refused when xu and a material are short")
	check(str(r.error) == "cannot_afford", "error is cannot_afford (got %s)" % str(r.error))
	var missing: Array = r.get("missing", [])
	check(missing.has("xu"), "missing names xu")
	check(missing.has(first_id), "missing names the short material")
	check(int(t.core.get_at("profile/xu", -1)) == int(c.xu) - 5, "atomic: no xu was taken")
	check(t.core.get_at(BaseRules.PATH, null) == null, "atomic: profile/base was not written")
	check(int(t.core.get_at("profile/materials/" + str(c.materials.keys()[1]), -1)) == int(c.materials[c.materials.keys()[1]]), "atomic: the payable material was not taken")


# AC-11.4: nâng ở cấp 5 → ok:false, error max_level.
func test_max_level() -> void:
	var core := CoreState.new()
	var svc = LocalService.new().setup(core, null)
	core.set_at(BaseRules.PATH, {"level": 5, "built_day": 1})
	var r: Dictionary = svc.request_now("base_upgrade")
	check(not r.ok, "refused at the top level")
	check(str(r.error) == "max_level", "error is max_level (got %s)" % str(r.error))
	check(int(core.get_at(BaseRules.PATH, {}).get("level", 0)) == 5, "the base is untouched")


# E2: a forged level:99 (or a string, or a half) is refused before anything
# is priced, even by a player who could pay — state never moves. A "level"
# that just repeats the real next level is tolerated (it matches state).
func test_forged_level_param() -> void:
	var t := _make()
	var r: Dictionary = t.svc.request_now("base_upgrade", {"level": 99})
	check(not r.ok, "E2: level:99 is refused")
	check(str(r.error) == "bad_level", "E2: the error is bad_level (got %s)" % str(r.error))
	check(t.core.get_at(BaseRules.PATH, null) == null, "E2: no base was written")
	check(int(t.core.get_at("profile/xu", -1)) == int(t.cost.xu), "E2: no xu was taken")
	check(not t.svc.request_now("base_upgrade", {"level": "1"}).ok, "a string level is refused")
	check(not t.svc.request_now("base_upgrade", {"level": 1.5}).ok, "a half level is refused")
	var ok: Dictionary = t.svc.request_now("base_upgrade", {"level": 1})
	check(ok.ok, "a level that repeats the state's next level is only a confirmation")
	check(int(t.core.get_at(BaseRules.PATH, {}).get("level", 0)) == 1, "the confirmation built level 1")


# T2 determinism: two identical services answer identically.
func test_determinism() -> void:
	var a := _make()
	var b := _make()
	var ra: Dictionary = a.svc.request_now("base_upgrade")
	var rb: Dictionary = b.svc.request_now("base_upgrade")
	check(ra.ok == rb.ok and str(ra.events) == str(rb.events), "identical states buy identically")


# --- US-12 (R2-G2): base_craft through the same LocalService ----------------

const CraftRules = preload("res://game/core/CraftRules.gd")
const Inventory = preload("res://game/life/shops/Inventory.gd")

# A service with the base at the given level, every material stocked to the
# largest amount any recipe asks for (recipes share materials, so per-recipe
# stocking would overwrite each other), and a real bag.
func _craft_make(level := 2) -> Dictionary:
	var core := CoreState.new()
	var inv := Inventory.new()
	var svc = LocalService.new().setup(core, inv)
	core.set_at("profile/base", {"level": level, "built_day": 1})
	for id in CraftRules.recipes():
		var mats: Dictionary = CraftRules.materials_of(CraftRules.recipe(id))
		for mat in mats:
			var path := "profile/materials/" + str(mat)
			core.set_at(path, maxi(int(core.get_at(path, 0)), int(mats[mat])))
	return {"svc": svc, "core": core, "inv": inv}


func test_base_craft_registered_on_every_local_service() -> void:
	var s = LocalService.new().setup(CoreState.new(), null)
	check(s.has_action("base_craft"), "LocalService.setup() registers base_craft (R2-G2)")


# AC-12.3: đủ nguyên liệu → trừ đúng, thêm món; the made ledger counts.
func test_craft_happy_path() -> void:
	var t := _craft_make(2)
	var first := str(CraftRules.recipes().keys()[0])
	var d: Dictionary = CraftRules.recipe(first)
	var mats: Dictionary = CraftRules.materials_of(d)
	var before := {}
	for mat in mats:
		before[mat] = int(t.core.get_at("profile/materials/" + str(mat), 0))
	var r: Dictionary = t.svc.request_now("base_craft", {"id": first})
	check(r.ok, "a stocked workshop crafts recipe %s: %s" % [first, r.error])
	for mat in mats:
		check(int(t.core.get_at("profile/materials/" + str(mat), -1)) == int(before[mat]) - int(mats[mat]), "material %s was spent by exactly the recipe's amount" % mat)
	check(t.inv.count(CraftRules.result_of(d)) == CraftRules.yield_of(d), "the product landed in the bag")
	var made = t.core.get_at(CraftRules.PATH, null)
	check(made is Dictionary and int(made.get("made", {}).get(first, 0)) == 1, "profile/crafts.made counts the craft once")
	# Crafting twice counts twice and needs the materials again.
	for mat in mats:
		t.core.set_at("profile/materials/" + str(mat), int(mats[mat]))
	var again: Dictionary = t.svc.request_now("base_craft", {"id": first})
	check(again.ok, "the second craft succeeds too: %s" % again.error)
	for mat in mats:
		check(int(t.core.get_at("profile/materials/" + str(mat), -1)) == 0, "the restocked material was spent to 0")
	check(int(t.core.get_at(CraftRules.PATH, {}).get("made", {}).get(first, 0)) == 2, "the ledger counts 2")


# AC-12.1 + AR2's locked: below the workshop door (and below a recipe's own
# min_base) nothing is spent, nothing is granted.
func test_craft_locked() -> void:
	var t := _craft_make(1)
	var first := str(CraftRules.recipes().keys()[0])
	var mats: Dictionary = CraftRules.materials_of(CraftRules.recipe(first))
	var before := {}
	for mat in mats:
		before[mat] = int(t.core.get_at("profile/materials/" + str(mat), 0))
	var r: Dictionary = t.svc.request_now("base_craft", {"id": first})
	check(not r.ok, "level 1: the workshop door is shut (AC-12.1)")
	check(str(r.error) == "locked", "error is locked (got %s)" % str(r.error))
	for mat in mats:
		check(int(t.core.get_at("profile/materials/" + str(mat), -1)) == int(before[mat]), "locked: material %s was not spent" % mat)
	check(t.inv.slots().is_empty(), "locked: nothing was granted")
	# A recipe that needs a higher base than the state has is locked too.
	t = _craft_make(2)
	var need := ""
	for id in CraftRules.recipes():
		if CraftRules.min_base_of(CraftRules.recipe(id)) > 2:
			need = str(id)
			break
	if need != "":
		var r2: Dictionary = t.svc.request_now("base_craft", {"id": need})
		check(not r2.ok and str(r2.error) == "locked", "a min_base above the base level is locked (got %s)" % str(r2.error))


# AC-12.3: thiếu → ok:false, KHÔNG trừ gì (atomic), and the refusal names
# exactly the short materials.
func test_craft_no_materials_atomic() -> void:
	var t := _craft_make(2)
	var first := str(CraftRules.recipes().keys()[0])
	var mats: Dictionary = CraftRules.materials_of(CraftRules.recipe(first))
	var short_mat := str(mats.keys()[0])
	var before := {}
	for mat in mats:
		before[mat] = int(t.core.get_at("profile/materials/" + str(mat), 0))
	t.core.set_at("profile/materials/" + short_mat, 0)
	var r: Dictionary = t.svc.request_now("base_craft", {"id": first})
	check(not r.ok, "a short material refuses the craft")
	check(str(r.error) == "no_materials", "error is no_materials (got %s)" % str(r.error))
	check((r.get("missing", []) as Array).has(short_mat), "missing names the short material")
	for mat in mats:
		var want := 0 if str(mat) == short_mat else int(before[mat])
		check(int(t.core.get_at("profile/materials/" + str(mat), -1)) == want, "atomic: material %s is unchanged" % mat)
	check(t.core.get_at(CraftRules.PATH, null) == null, "atomic: the made ledger was not written")
	check(t.inv.slots().is_empty(), "atomic: nothing was granted")


# AR2's bag_full: the product must land in the bag — a full bag refuses
# BEFORE anything is spent; one free slot is enough.
func test_craft_bag_full() -> void:
	var t := _craft_make(2)
	var first := str(CraftRules.recipes().keys()[0])
	var d: Dictionary = CraftRules.recipe(first)
	var mats: Dictionary = CraftRules.materials_of(d)
	var before := {}
	for mat in mats:
		before[mat] = int(t.core.get_at("profile/materials/" + str(mat), 0))
	t.inv.add("vo", 10 * t.inv.max_slots) # stack 10 x every slot: the bag is full
	var r: Dictionary = t.svc.request_now("base_craft", {"id": first})
	check(not r.ok, "a full bag refuses the craft")
	check(str(r.error) == "bag_full", "error is bag_full (got %s)" % str(r.error))
	for mat in mats:
		check(int(t.core.get_at("profile/materials/" + str(mat), -1)) == int(before[mat]), "bag_full: material %s was not spent" % mat)
	check(t.core.get_at(CraftRules.PATH, null) == null, "bag_full: the ledger was not written")
	check(t.inv.count(CraftRules.result_of(d)) == 0, "bag_full: nothing was granted")
	t.inv.remove("vo", 10) # one slot comes free
	var ok: Dictionary = t.svc.request_now("base_craft", {"id": first})
	check(ok.ok, "one free slot is enough: %s" % ok.error)
	check(t.inv.count(CraftRules.result_of(d)) == 1, "the product landed in the freed slot")


# A forged id (a number, an unknown string, a missing key) is bad_recipe and
# changes nothing — E2's shape for the workshop.
func test_craft_bad_recipe() -> void:
	var t := _craft_make(2)
	for bad in [{"id": "khong_co_mon_nay"}, {"id": 99}, {"id": 1.5}, {}]:
		var r: Dictionary = t.svc.request_now("base_craft", bad)
		check(not r.ok and str(r.error) == "bad_recipe", "a forged %s is bad_recipe" % str(bad))
	check(t.inv.slots().is_empty() and t.core.get_at(CraftRules.PATH, null) == null, "a forged id changes nothing")


# Without a bag the generic grant's mailbox fallback applies (the service
# contract for every item grant) — the craft still succeeds and the ledger
# is written.
func test_craft_without_inventory_goes_to_mailbox() -> void:
	var core := CoreState.new()
	var svc = LocalService.new().setup(core, null)
	core.set_at("profile/base", {"level": 2, "built_day": 1})
	var first := str(CraftRules.recipes().keys()[0])
	var mats: Dictionary = CraftRules.materials_of(CraftRules.recipe(first))
	for mat in mats:
		core.set_at("profile/materials/" + str(mat), int(mats[mat]))
	var r: Dictionary = svc.request_now("base_craft", {"id": first})
	check(r.ok, "without a bag the craft still succeeds: %s" % r.error)
	check(int(core.get_at("profile/mailbox/" + CraftRules.result_of(CraftRules.recipe(first)), 0)) == 1, "the product sits in the mailbox")
	check(int(core.get_at(CraftRules.PATH, {}).get("made", {}).get(first, 0)) == 1, "the ledger is written all the same")
