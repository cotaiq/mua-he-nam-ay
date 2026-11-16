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
