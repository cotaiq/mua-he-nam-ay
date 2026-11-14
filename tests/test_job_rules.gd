extends "res://tests/TestCase.gd"
# Villager jobs (3c Task 5): the daily deal, rewards and the state machine.

const JobRules = preload("res://game/life/village/JobRules.gd")
const Items = preload("res://game/life/shops/Items.gd")

const VILLAGERS := ["Person_004", "Person_007", "Person_012", "Person_015", "Person_018", "Person_021", "Person_037"]


func _sig(jobs: Array) -> String:
	return JSON.stringify(jobs)


func test_same_day_same_jobs() -> void:
	for day in [0, 1, 20000, 20723]:
		check(_sig(JobRules.daily_jobs(day, VILLAGERS)) == _sig(JobRules.daily_jobs(day, VILLAGERS)), "day %d deals the same jobs twice" % day)
	# the villager list's order doesn't matter
	var shuffled := VILLAGERS.duplicate()
	shuffled.reverse()
	check(_sig(JobRules.daily_jobs(20723, VILLAGERS)) == _sig(JobRules.daily_jobs(20723, shuffled)), "order of villager ids doesn't change the deal")


func test_different_days_usually_differ() -> void:
	var differ := 0
	for day in range(20700, 20730):
		if _sig(JobRules.daily_jobs(day, VILLAGERS)) != _sig(JobRules.daily_jobs(day + 1, VILLAGERS)):
			differ += 1
	check(differ >= 27, "consecutive days differ (%d/30)" % differ)


func test_three_distinct_templates_and_givers() -> void:
	var saw_mother := false
	for day in range(20700, 20760):
		var jobs := JobRules.daily_jobs(day, VILLAGERS)
		check(jobs.size() == 3, "3 jobs a day")
		var templates := {}
		var givers := {}
		for j in jobs:
			templates[j.template] = true
			givers[j.giver] = true
			check(JobRules.TEMPLATES.has(j.template), "known template " + str(j.template))
			check(j.giver == "me" or j.giver in VILLAGERS, "giver from the pool")
			check(j.state == JobRules.OFFERED, "starts offered")
			if j.template == "mang_thu":
				check(j.params.to in VILLAGERS and j.params.to != j.giver, "letter goes to another villager")
			if j.template == "mua_do":
				check(Items.has(j.params.item), "errand item exists")
			if j.template == "cau_ca":
				check(str(j.params.fish).begins_with("ca_") and Items.has(j.params.fish), "fish species")
			if j.giver == "me":
				saw_mother = true
		check(templates.size() == 3, "3 distinct templates on day %d" % day)
		check(givers.size() == 3, "3 distinct givers on day %d" % day)
	check(saw_mother, "Mẹ gives a job on some days")
	# Mẹ is in the pool even with no villagers at all
	var alone := JobRules.daily_jobs(5, [])
	check(alone.size() == 1 and alone[0].giver == "me" and alone[0].template != "mang_thu", "Mẹ alone gets one job, never a letter")


func test_rewards_in_range() -> void:
	for day in range(0, 200):
		for j in JobRules.daily_jobs(day, VILLAGERS):
			check(j.xu >= 15 and j.xu <= 40, "xu in 15..40 (got %d)" % j.xu)
			check(j.xp >= 30 and j.xp <= 60, "xp in 30..60 (got %d)" % j.xp)


func test_state_transitions() -> void:
	var j: Dictionary = JobRules.daily_jobs(20723, VILLAGERS)[0]
	check(not JobRules.complete(j), "offered can't jump to done")
	check(j.state == "offered", "still offered")
	check(JobRules.accept(j), "offered → active")
	check(j.state == "active", "now active")
	check(not JobRules.accept(j), "can't accept twice")
	check(JobRules.complete(j), "active → done")
	check(j.state == "done", "now done")
	check(not JobRules.complete(j) and not JobRules.accept(j), "done is final")


func test_turn_in_needs_and_text() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var mango := JobRules.make_job("hai_xoai", "Person_004", rng)
	check(mango.params.n == 3 and JobRules.needs(mango) == {"item": "xoai", "n": 3}, "3 xoài")
	var fish := JobRules.make_job("cau_ca", "me", rng)
	check(JobRules.needs(fish).n == 1 and str(JobRules.needs(fish).item).begins_with("ca_"), "one fish")
	check(JobRules.needs(JobRules.make_job("dat_trau", "me", rng)).is_empty(), "the buffalo isn't a bag job")
	var toast := JobRules.done_toast(mango)
	check(toast == "Xong việc: Hái 3 quả xoài +%d xu +%d KN" % [mango.xu, mango.xp], "done toast wording: " + toast)
	var line := JobRules.offer_line(JobRules.make_job("dat_trau", "Person_004", rng), "Bác Tư")
	check(line.begins_with("Cháu ơi, dắt giùm bác con trâu về chuồng nhé!"), "offer line: " + line)
	check(JobRules.offer_line(JobRules.make_job("hai_xoai", "me", rng), "Mẹ").begins_with("Con ơi"), "Mẹ calls the player con")


func test_save_round_trip() -> void:
	var jobs := JobRules.daily_jobs(20723, VILLAGERS)
	JobRules.accept(jobs[1])
	var d := JSON.parse_string(JSON.stringify(JobRules.to_dict(20723, jobs))) as Dictionary
	var back := JobRules.from_dict(d, 20723, VILLAGERS)
	check(back.size() == 3 and back[1].state == "active", "same day keeps states")
	check(_sig(back) == _sig(jobs), "same day restores the jobs exactly")
	var next := JobRules.from_dict(d, 20724, VILLAGERS)
	check(_sig(next) == _sig(JobRules.daily_jobs(20724, VILLAGERS)), "a new day deals fresh jobs")
	check(JobRules.from_dict({}, 20724, VILLAGERS).size() == 3, "an old save without jobs deals today's")


func test_letter_is_not_sellable() -> void:
	var Shops = preload("res://game/life/shops/Shops.gd")
	check(Items.has("thu") and Items.DATA["thu"].kind == "quest" and Items.DATA["thu"].sellable == false, "thu is a quest item marked not sellable")
	for def in Shops.DEFS:
		check(not Shops.buys_item(def, "thu"), "%s won't buy the letter" % def.id)
	check(Shops.buys_item(Shops.DEFS[2], "ca_ro"), "sellable items still sell")
