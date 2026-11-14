extends "res://tests/TestCase.gd"

const FarmRules = preload("res://game/life/farm/FarmRules.gd")


static func _tile(kind: String, state: String, crop: String, last_unix: int, water_unix: int = 0, progress: float = 0.0) -> Dictionary:
	return {
		"kind": kind,
		"state": state,
		"crop": crop,
		"planted_unix": last_unix,
		"water_unix": water_unix,
		"progress": progress,
		"last_unix": last_unix,
	}


func test_ripe_exactly_at_grow_s_when_watered_whole_period() -> void:
	var grow_s: int = FarmRules.CROPS.rau_muong.grow_s
	var t := _tile("bed", "planted", "rau_muong", 0, 0)
	FarmRules.advance(t, grow_s)
	near(t.progress, 1.0, "fully watered growth reaches 1.0 exactly at grow_s")
	check(FarmRules.stage(t) == 3, "ripe stage at grow_s when watered throughout")


func test_unwatered_growth_is_40_percent() -> void:
	var grow_s: int = FarmRules.CROPS.cai.grow_s
	# water_unix stays 0, so WATER_S window (0..WATER_S) already expired before start (last_unix = WATER_S).
	var t := _tile("bed", "planted", "cai", FarmRules.WATER_S, 0)
	FarmRules.advance(t, FarmRules.WATER_S + grow_s)
	near(t.progress, FarmRules.DRY_RATE, "fully dry growth over one grow_s reaches DRY_RATE")


func test_watering_expiry_boundary_splits_correctly() -> void:
	var grow_s: int = FarmRules.CROPS.bi_ngo.grow_s
	var t := _tile("bed", "planted", "bi_ngo", 0, 0)
	# Water expires at WATER_S (3h). Advance 1h past expiry: 3h full-rate + 1h dry-rate.
	var now: int = FarmRules.WATER_S + 3600
	FarmRules.advance(t, now)
	var expected: float = float(FarmRules.WATER_S) / float(grow_s) + (3600.0 / float(grow_s)) * FarmRules.DRY_RATE
	near(t.progress, expected, "growth splits exactly at the water-expiry boundary")


func test_offline_growth_over_10h_gap() -> void:
	var grow_s: int = FarmRules.CROPS.lua.grow_s
	var t := _tile("paddy", "planted", "lua", 0, 0)
	var gap := 36000 # 10h
	FarmRules.advance(t, gap)
	var wet: int = mini(gap, FarmRules.WATER_S)
	var dry: int = gap - wet
	var expected: float = (float(wet) / float(grow_s)) + (float(dry) / float(grow_s)) * FarmRules.DRY_RATE
	near(t.progress, expected, "growth integrates correctly across a 10h offline gap")
	check(t.last_unix == gap, "last_unix advances to now after an offline gap")


func test_progress_clamps_to_1() -> void:
	var grow_s: int = FarmRules.CROPS.rau_muong.grow_s
	var t := _tile("bed", "planted", "rau_muong", 0, 0)
	FarmRules.advance(t, grow_s * 3)
	near(t.progress, 1.0, "progress clamps at 1.0 even with excess watered growth")


func test_stage_thresholds() -> void:
	var t := _tile("bed", "planted", "rau_muong", 0, 0, 0.0)
	check(FarmRules.stage(t) == 0, "progress 0.0 is stage 0")
	t.progress = 0.24
	check(FarmRules.stage(t) == 0, "progress just below 0.25 is stage 0")
	t.progress = 0.25
	check(FarmRules.stage(t) == 1, "progress 0.25 is stage 1")
	t.progress = 0.59
	check(FarmRules.stage(t) == 1, "progress just below 0.6 is stage 1")
	t.progress = 0.6
	check(FarmRules.stage(t) == 2, "progress 0.6 is stage 2")
	t.progress = 0.99
	check(FarmRules.stage(t) == 2, "progress just below 1.0 is stage 2")
	t.progress = 1.0
	check(FarmRules.stage(t) == 3, "progress 1.0 is stage 3 (ripe)")


func test_hoe_action() -> void:
	var t := _tile("bed", "wild", "", 0)
	check(FarmRules.can(t, "hoe", "cuoc") == true, "hoe on wild tile with cuoc is allowed")
	check(FarmRules.can(t, "hoe", "binh_tuoi") == false, "hoe requires cuoc")
	var tilled := _tile("bed", "tilled", "", 0)
	check(FarmRules.can(tilled, "hoe", "cuoc") == false, "hoe not allowed once already tilled")
	var res: Dictionary = FarmRules.apply(t, "hoe", "cuoc", 0)
	check(res.ok == true, "hoe apply succeeds")
	check(t.state == "tilled", "hoe apply sets state to tilled")


func test_plant_action_bed_and_paddy_seed_matching() -> void:
	var bed := _tile("bed", "tilled", "", 0)
	check(FarmRules.can(bed, "plant", "hat_rau_muong") == true, "bed accepts matching bed-crop seed")
	check(FarmRules.can(bed, "plant", "hat_lua") == false, "bed rejects hat_lua")
	var paddy := _tile("paddy", "tilled", "", 0)
	check(FarmRules.can(paddy, "plant", "hat_lua") == true, "paddy accepts hat_lua")
	check(FarmRules.can(paddy, "plant", "hat_rau_muong") == false, "paddy rejects bed-crop seed")
	var wild := _tile("bed", "wild", "", 0)
	check(FarmRules.can(wild, "plant", "hat_rau_muong") == false, "plant requires tilled state")
	var res: Dictionary = FarmRules.apply(bed, "plant", "hat_cai", 100)
	check(res.ok == true, "plant apply succeeds")
	check(bed.state == "planted" and bed.crop == "cai", "plant apply sets state/crop")
	check(bed.progress == 0.0 and bed.planted_unix == 100, "plant apply resets progress and timestamps")


func test_water_action() -> void:
	var t := _tile("bed", "planted", "rau_muong", 0, 0, 0.5)
	check(FarmRules.can(t, "water", "binh_tuoi") == true, "water allowed on unripe planted tile with binh_tuoi")
	check(FarmRules.can(t, "water", "cuoc") == false, "water requires binh_tuoi")
	var ripe := _tile("bed", "planted", "rau_muong", 0, 0, 1.0)
	check(FarmRules.can(ripe, "water", "binh_tuoi") == false, "water not allowed once ripe")
	var wild := _tile("bed", "wild", "", 0)
	check(FarmRules.can(wild, "water", "binh_tuoi") == false, "water requires a planted tile")
	var res: Dictionary = FarmRules.apply(t, "water", "binh_tuoi", 500)
	check(res.ok == true, "water apply succeeds")
	check(t.water_unix == 500, "water apply sets water_unix to now")


func test_harvest_action() -> void:
	var ripe := _tile("bed", "planted", "rau_muong", 0, 0, 1.0)
	check(FarmRules.can(ripe, "harvest", "") == true, "harvest allowed when ripe")
	var unripe := _tile("bed", "planted", "rau_muong", 0, 0, 0.9)
	check(FarmRules.can(unripe, "harvest", "") == false, "harvest not allowed before ripe")
	var res: Dictionary = FarmRules.apply(ripe, "harvest", "", 900)
	check(res.ok == true, "harvest apply succeeds")
	check(ripe.state == "tilled" and ripe.crop == "", "harvest apply clears the tile back to tilled")


func test_harvest_yield_range() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 13
	var seed_back_seen := false
	var no_seed_back_seen := false
	for i in 500:
		var y: Dictionary = FarmRules.harvest_yield(rng)
		check(y.count >= 2 and y.count <= 4, "harvest yield count in [2,4] (got %s)" % y.count)
		if y.seed_back:
			seed_back_seen = true
		else:
			no_seed_back_seen = true
	check(seed_back_seen, "seed_back true does occur across trials")
	check(no_seed_back_seen, "seed_back false does occur across trials")
