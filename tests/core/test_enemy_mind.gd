extends "res://tests/TestCase.gd"
# EnemyMind (game/core/EnemyMind.gd): the pure choice of an enemy from what it
# knows, and the temperaments table it reads. Same context -> same choice.

const EnemyMind = preload("res://game/core/EnemyMind.gd")
const StimulusField = preload("res://game/core/StimulusField.gd")
const Types = preload("res://game/EnemyTypes.gd")


func _act(kind: String, c: Dictionary) -> String:
	return str(EnemyMind.decide(EnemyMind.temper(kind), c).act)


func test_every_enemy_kind_has_a_temperament() -> void:
	var rows: Dictionary = preload("res://game/core/DataStore.gd").table("temperaments").get("kinds", {})
	for k in Types.DATA:
		check(rows.has(k), "temperament for %s" % k)
	for k in rows:
		check(str(rows[k].get("stance", "")) in ["hostile", "territorial", "skittish", "sly", "crook"], "%s stance known" % k)


func test_hostile_dog_attacks_what_it_sees_and_flees_when_broken() -> void:
	check(_act("dog", {"aware": true, "dist": 6.0}) == "attack", "a calm dog that sees the child attacks")
	check(_act("dog", {"aware": false}) == "patrol", "nothing seen, nothing heard: patrols")
	check(_act("dog", {"aware": false, "suspect": true}) == "investigate", "a noise: goes to look")
	check(_act("dog", {"aware": true, "dist": 6.0, "fear": 2.0}) == "flee", "fear over its courage: runs")
	check(_act("dog", {"aware": true, "dist": 6.0, "fear": 1.3}) == "attack", "shaken but whole: still fights")
	check(_act("dog", {"aware": true, "dist": 6.0, "fear": 1.3, "hp_frac": 0.2}) == "flee", "as shaken and badly hurt: runs")
	check(_act("dog", {"aware": true, "dist": 1.5, "fear": 3.0, "cornered": true}) == "attack", "cornered: fights however afraid")


func test_ghosts_never_flee() -> void:
	check(_act("ghost", {"aware": true, "dist": 5.0, "fear": 4.0, "hp_frac": 0.05}) == "attack", "a ghost has no fear")


func test_stag_warns_outside_its_ground_and_charges_inside() -> void:
	check(_act("stag", {"aware": true, "dist": 12.0, "player_home": 15.0}) == "watch", "child passing at a distance: it watches")
	check(_act("stag", {"aware": true, "dist": 5.0, "player_home": 6.0}) == "attack", "inside its ground: charges")
	check(_act("stag", {"aware": true, "dist": 12.0, "player_home": 15.0, "provoked": true}) == "attack", "an arrow from afar: charges anyway")


func test_fox_is_curious_with_a_quiet_child_and_bolts_from_a_loud_one() -> void:
	check(_act("fox", {"aware": true, "dist": 12.0, "loud": false}) == "stalk", "quiet child far off: creeps closer")
	check(_act("fox", {"aware": true, "dist": 6.0, "loud": true}) == "flee", "a child running at it: bolts")
	check(_act("fox", {"aware": true, "dist": 4.0, "loud": false}) == "flee", "even a quiet child is too close at 4 m")
	var wary := _act("fox", {"aware": true, "dist": 5.0, "loud": false, "wary": 1.0})
	check(wary == "flee", "a fox of a hunted meadow keeps further off (got %s)" % wary)


func test_skittish_rats_freeze_bolt_and_bite_when_trapped() -> void:
	check(_act("field_rat", {"aware": true, "dist": 10.0, "loud": false}) == "watch", "far: freezes and watches")
	check(_act("field_rat", {"aware": true, "dist": 5.0, "loud": true}) == "flee", "a running child: bolts")
	check(_act("field_rat", {"aware": true, "dist": 1.0, "cornered": true}) == "attack", "trapped: bites")


func test_a_pack_waits_for_its_mates() -> void:
	var c := {"aware": true, "dist": 8.0, "allies_coming": true, "allies_close": 0}
	check(_act("dog", c) == "hold", "alone with mates on the way: holds off")
	c.allies_close = 2
	check(_act("dog", c) == "attack", "the pack is here: attacks")
	c.allies_close = 0
	c.provoked = true
	check(_act("dog", c) == "attack", "hit while waiting: attacks at once")


func test_crooks_fear_a_famous_child() -> void:
	check(_act("thief", {"aware": true, "dist": 6.0}) == "attack", "an unknown child: the pickpocket sidles up")
	check(_act("thief", {"aware": true, "dist": 6.0, "notoriety": 0.5}) == "attack", "a child of some name: still tempting")
	check(_act("thief", {"aware": true, "dist": 6.0, "notoriety": 1.0}) == "watch", "the child who catches crooks: it only eyes them")
	check(_act("thief", {"aware": true, "dist": 6.0, "notoriety": 1.0, "fear": 0.4}) == "flee", "and with a fright on top it slips away")


func test_leash_brings_it_home() -> void:
	check(_act("dog", {"aware": true, "dist": 6.0, "home_dist": 50.0, "leash": 40.0}) == "return", "past its leash: goes home")
	check(_act("dog", {"aware": true, "dist": 6.0, "home_dist": 50.0, "leash": 40.0, "provoked": true}) == "attack", "unless it is being hit")


func test_fear_grows_from_blows_blasts_and_panic_and_fades() -> void:
	var f := EnemyMind.fear_step(0.0, 0.25, {"blast": 1.0})
	check(is_equal_approx(f, EnemyMind.BLAST_FEAR), "a full blast")
	f = EnemyMind.fear_step(f, 0.25, {"panic": 1.0, "hurt": 0.5})
	check(f > EnemyMind.BLAST_FEAR + EnemyMind.PANIC_FEAR, "a mate's panic and a blow add up")
	var later := EnemyMind.fear_step(f, 10.0)
	check(later < f, "fear fades with time")
	check(EnemyMind.fear_step(0.0, 100.0) == 0.0, "never below zero")


func test_decision_reports_its_scores() -> void:
	var d := EnemyMind.decide(EnemyMind.temper("dog"), {"aware": true, "dist": 6.0})
	check(d.scores is Dictionary and d.scores.has("attack") and str(d.why) != "", "scores and a reason for the debugger")
	var again := EnemyMind.decide(EnemyMind.temper("dog"), {"aware": true, "dist": 6.0})
	check(str(d.act) == str(again.act) and d.scores == again.scores, "same context, same choice")


func test_stimulus_field_reach_since_and_expiry() -> void:
	var f := StimulusField.new()
	var a := f.emit("step", Vector3(0, 0, 0), 5.0, "player")
	f.emit("blast", Vector3(30, 0, 0), 12.0, "player", {"power": 1.0})
	check(f.sensed(Vector3(3, 0, 0), 0).size() == 1, "the footstep reaches 3 m, the blast 27 m away does not")
	check(f.sensed(Vector3(20, 0, 0), 0).size() == 1, "the blast reaches 10 m from it")
	check(f.sensed(Vector3(3, 0, 0), a).is_empty(), "already heard: not again")
	check(f.sensed(Vector3(3, 0, 0), 0, 0.5).is_empty(), "half the hearing: 3 m is out of a 5 m step's half")
	check(f.sensed(Vector3(0, 20, 0), 0).is_empty(), "a floor apart: not heard")
	check(f.sensed(Vector3(3, 0, 0), 0, 1.0, [], "player").is_empty(), "its own noises left out")
	f.advance(3.0)
	check(f.count() == 0, "gone after their time")
	for i in StimulusField.MAX_ITEMS + 20:
		f.emit("step", Vector3.ZERO, 1.0)
	check(f.count() == StimulusField.MAX_ITEMS, "a burst never grows past the cap")
	var s: Dictionary = {"pos": Vector3.ZERO, "r": 10.0}
	check(is_equal_approx(StimulusField.strength(s, Vector3(5, 0, 0)), 0.5), "half way: half strength")


# A busy moment: a full field (256 stimuli) heard by 100 enemies, then each
# decides: the per-tick cost of the systemic layer stays a small slice of a frame.
func test_cost_of_a_busy_tick() -> void:
	var f := StimulusField.new()
	for i in StimulusField.MAX_ITEMS:
		f.emit(["step", "clash", "blast", "call"][i % 4], Vector3(float(i % 40) * 3.0, 0.0, float(i / 40) * 3.0), 12.0, "player", {"power": 1.0})
	var t := EnemyMind.temper("dog")
	var t0 := Time.get_ticks_usec()
	var heard := 0
	for e in 100:
		var at := Vector3(float(e % 10) * 12.0, 0.0, float(e / 10) * 2.0)
		heard += f.sensed(at, 0).size()
		EnemyMind.decide(t, {"aware": e % 2 == 0, "suspect": true, "dist": 8.0, "fear": 0.5})
	var ms := float(Time.get_ticks_usec() - t0) / 1000.0
	print("SYSTEMIC busy tick: 100 enemies x 256 stimuli, %d heard, %.2f ms" % [heard, ms])
	check(heard > 0, "they hear things")
	check(ms < 50.0, "a busy tick stays cheap (%.2f ms, budget 50 ms; enemies think 4 times a second, not every frame)" % ms)
