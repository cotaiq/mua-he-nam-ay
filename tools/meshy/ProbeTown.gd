extends SceneTree
# tools/meshy/ProbeTown.gd — which city plan buildings get a Meshy model
# (WorldTown's CityJob._pick_meshy over the whole plan), how much each model is
# used and stretched, and how long fitting the town models takes (headless).
#   godot --headless --path D:/game --script res://tools/meshy/ProbeTown.gd

const WorldTerrain = preload("res://game/world/WorldTerrain.gd")
const WorldTown = preload("res://game/world/WorldTown.gd")
const CityPlan = preload("res://game/world/CityPlan.gd")


func _init() -> void:
	var t = WorldTerrain.new()
	if not t.load_meta():
		print("no terrain")
		quit(1)
		return
	var plan = CityPlan.new()
	plan.generate(t)
	var town = WorldTown.new()
	var t0 := Time.get_ticks_msec()
	town._town_table()
	print("town table: %d models in %d ms" % [town._town_models.size(), Time.get_ticks_msec() - t0])
	var job = WorldTown.CityJob.new()
	job.models = town._town_models
	var used := {}
	var n_meshy := 0
	var n_walk := 0
	var n_none := 0
	var sx_lo := INF
	var sx_hi := -INF
	var fl_err := 0
	for b: Dictionary in plan.buildings:
		var pick: Array = job._pick_meshy(b)
		if pick.is_empty():
			if int(b.style) == 0 and job.models.size() > 0:
				var bw := maxf(3.0, float(b.w)) - 0.15
				var bd := maxf(4.0, float(b.d)) - 0.15
				if WorldTown.TownMeshes.shop_kind(int(b.seed)) >= 0 and minf(bd * 0.6, 7.5) >= 4.0 and bw >= 3.4 and ((int(b.seed) & 0x7fffffff) >> 9) % 4 == 0:
					n_walk += 1
					continue
			n_none += 1
			continue
		n_meshy += 1
		var name: String = job.models[int(pick[0])].name
		used[name] = int(used.get(name, 0)) + 1
		sx_lo = minf(sx_lo, float(pick[1]))
		sx_hi = maxf(sx_hi, float(pick[1]))
		fl_err += absi(int(job.models[int(pick[0])].floors) - int(b.floors))
	print("buildings %d: meshy %d, walk-in shops %d, no fit %d; x stretch %.2f..%.2f, mean storey error %.2f" % [plan.buildings.size(), n_meshy, n_walk, n_none, sx_lo, sx_hi, float(fl_err) / maxf(1.0, float(n_meshy))])
	for n in used:
		print("  %-18s %d" % [n, used[n]])
	for m: Dictionary in town._town_models:
		print("  model %-18s nat %s floors %d boxes %d" % [m.name, m.nat, m.floors, (m.boxes as Array).size()])
	town.free()
	quit(0)
