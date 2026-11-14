extends "res://tests/TestCase.gd"
# Triệu Hồi Đom Đóm (M): a procedural swarm (game/vfx/FireflySwarm.gd) that circles
# the child, follows with a lag, sends a firefly at an enemy once a second (the
# damage lands when it arrives), calls it back, and disperses at the end.

const Swarm = preload("res://game/vfx/FireflySwarm.gd")
const PlayerSkillsScript = preload("res://game/PlayerSkills.gd")
const CombatScript = preload("res://game/Combat.gd")
const Stats = preload("res://game/PlayerStats.gd")
const SkillsScript = preload("res://game/Skills.gd")

const DT := 1.0 / 60.0


class FakeEnemy:
	extends RefCounted
	var global_position := Vector3.ZERO
	var alive := true

	func is_alive() -> bool:
		return alive


class FakeCombat:
	extends "res://game/Combat.gd"
	var hits: Array = []

	func hit_sphere(center: Vector3, radius: float, dmg: float, push: float, tags := {}) -> int:
		hits.append({"center": center, "radius": radius, "dmg": dmg, "push": push, "tags": tags})
		return 1


class FakePlayer:
	extends RefCounted
	var global_position := Vector3.ZERO


class FakeGame:
	extends RefCounted
	var player = FakePlayer.new()
	var scene_root: Node3D = null
	var toasts: Array = []

	func _toast(text: String, _big := false) -> void:
		toasts.append(text)


func _swarm(anchor := Vector3.ZERO) -> Node3D:
	var s: Node3D = Swarm.new()
	s.setup(16, 7)
	s.begin(anchor)
	return s


func _run(s: Node3D, anchor: Vector3, seconds: float) -> void:
	for i in int(seconds / DT):
		s.step(DT, anchor)


func test_orbits_round_the_child_and_blinks() -> void:
	var s := _swarm()
	_run(s, Vector3.ZERO, 3.0)
	var chest := Vector3(0.0, Swarm.CENTER_LIFT, 0.0)
	check(s.count >= 12 and s.count <= 20, "12-20 fireflies (%d)" % s.count)
	check(s.max_distance_from(chest) < 3.6, "every firefly orbits within 3.6 m (%0.2f)" % s.max_distance_from(chest))
	var radii := []
	var heights := []
	for i in s.count:
		var d: Vector3 = s.firefly_pos(i) - chest
		radii.append(Vector2(d.x, d.z).length())
		heights.append(d.y)
	check(radii.max() - radii.min() > 0.8, "varied orbit radii")
	check(heights.max() - heights.min() > 0.8, "varied heights")
	check(s.busy_count() == 0, "no dart without an enemy")
	# the lights: one omni, no shadow
	var lights := 0
	for c in s.get_children():
		if c is OmniLight3D:
			lights += 1
			check(not c.shadow_enabled, "the light casts no shadow")
			check(c.light_energy > 0.3, "it lights the dark (%0.2f)" % c.light_energy)
	check(lights == 1, "one light")
	# the blink differs from one firefly to the next
	var seen := {}
	for i in s.count:
		seen[snappedf(s._bright[i], 0.05)] = true
	check(seen.size() >= 4, "different blink phases (%d)" % seen.size())
	s.free()


func test_follows_a_moving_player_with_a_lag() -> void:
	var s := _swarm()
	var p := Vector3.ZERO
	var worst := 0.0
	for i in 300: # 5 s at a run
		p += Vector3(6.0 * DT, 0.0, 0.0)
		s.step(DT, p)
		worst = maxf(worst, s.max_distance_from(p + Vector3(0.0, Swarm.CENTER_LIFT, 0.0)))
	check(worst < 7.0, "the swarm never trails far behind (%0.2f)" % worst)
	check(s.center().x < p.x, "it lags a little behind a runner")
	check(s.center().x > p.x - 3.0, "but keeps up (%0.2f behind)" % (p.x - s.center().x))
	_run(s, p, 3.0)
	check(s.max_distance_from(p + Vector3(0.0, Swarm.CENTER_LIFT, 0.0)) < 3.6, "and settles round the child again")
	# a teleport (fast travel) takes it along at once
	p += Vector3(500.0, 0.0, 0.0)
	s.step(DT, p)
	check(s.center().distance_to(p + Vector3(0.0, Swarm.CENTER_LIFT, 0.0)) < 0.01, "snaps after a teleport")
	s.free()


func test_a_dart_reaches_the_enemy_and_comes_back() -> void:
	var s := _swarm()
	_run(s, Vector3.ZERO, 1.0)
	var e := FakeEnemy.new()
	e.global_position = Vector3(5.0, 0.0, 2.0)
	var hits: Array = []
	s.struck.connect(func(t, pt: Vector3, lead: bool): hits.append({"t": t, "pt": pt, "lead": lead}))
	check(s.dart(e) == 2, "a lead and a follower are sent")
	check(s.busy_count() >= 1, "a firefly is away from the orbit")
	var arrived_at := -1.0
	var lead_idx := -1
	for i in 120:
		s.step(DT, Vector3.ZERO)
		if lead_idx < 0:
			for k in s.count:
				if s.firefly_state(k) == Swarm.OUT:
					lead_idx = k
		if arrived_at < 0.0 and hits.size() > 0:
			arrived_at = i * DT
	check(arrived_at >= 0.0 and arrived_at < 1.0, "the dart lands within a second (%0.2f)" % arrived_at)
	check(hits.size() == 2, "both fireflies land (%d)" % hits.size())
	check(hits[0].lead and not hits[1].lead, "the lead lands first and carries the hit")
	check(hits[0].t == e, "the hit names the enemy")
	check(hits[0].pt.distance_to(e.global_position + Swarm.AIM_LIFT) < 0.05, "it lands on the enemy (%s)" % str(hits[0].pt))
	# it flies there: somewhere mid-dart the firefly was far from both ends
	_run(s, Vector3.ZERO, 2.0)
	check(s.busy_count() == 0, "all darts are back in the swarm")
	check(s.max_distance_from(Vector3(0.0, Swarm.CENTER_LIFT, 0.0)) < 3.6, "and orbit the child again")
	s.free()


func test_the_dart_follows_a_moving_enemy() -> void:
	var s := _swarm()
	_run(s, Vector3.ZERO, 1.0)
	var e := FakeEnemy.new()
	e.global_position = Vector3(6.0, 0.0, 0.0)
	var hits: Array = []
	s.struck.connect(func(t, pt: Vector3, lead: bool): if lead: hits.append([pt, t.global_position + Swarm.AIM_LIFT]))
	s.dart(e)
	for i in 80:
		e.global_position += Vector3(0.0, 0.0, 4.0 * DT)
		s.step(DT, Vector3.ZERO)
	check(hits.size() == 1, "landed")
	check(hits.size() == 1 and hits[0][0].distance_to(hits[0][1]) < 4.0 * DT + 0.05, "on the enemy where it had moved to, not where it was")
	check(hits.size() == 1 and hits[0][0].z > 1.0, "the dart bent towards the new spot (%s)" % str(hits[0][0]))
	# an enemy that vanished mid-dart: the firefly still lands on its last spot
	var s2 := _swarm()
	_run(s2, Vector3.ZERO, 1.0)
	var e2 := FakeEnemy.new()
	e2.global_position = Vector3(4.0, 0.0, 0.0)
	var got: Array = []
	s2.struck.connect(func(_t, pt: Vector3, _l): got.append(pt))
	s2.dart(e2)
	s2.step(DT, Vector3.ZERO)
	e2 = null # freed (a RefCounted drops with its last reference)
	for i in 80:
		s2.step(DT, Vector3.ZERO)
	check(got.size() == 2, "still lands (%d)" % got.size())
	s.free()
	s2.free()


func test_no_two_darts_use_the_same_firefly() -> void:
	var s := _swarm()
	_run(s, Vector3.ZERO, 1.0)
	var e := FakeEnemy.new()
	e.global_position = Vector3(5.0, 0.0, 0.0)
	var sent := 0
	for n in 20:
		sent += s.dart(e)
	check(sent <= s.count, "never more darts than fireflies (%d)" % sent)
	check(s.dart(e) == 0, "none left to send")
	s.free()


func test_finish_disperses_upward_and_frees_itself() -> void:
	var host := Node3D.new()
	Engine.get_main_loop().root.add_child(host)
	var s: Node3D = Swarm.new()
	s.setup(16, 3)
	host.add_child(s)
	s.begin(Vector3.ZERO)
	_run(s, Vector3.ZERO, 1.0)
	var y0 := 0.0
	for i in s.count:
		y0 += s.firefly_pos(i).y
	s.finish()
	check(s.is_finishing(), "finishing")
	_run(s, Vector3.ZERO, 1.0)
	var y1 := 0.0
	for i in s.count:
		y1 += s.firefly_pos(i).y
	check(y1 > y0 + s.count * 1.0, "they drift upward (%0.1f -> %0.1f)" % [y0, y1])
	check(s.dart(FakeEnemy.new()) == 0, "no darts while dispersing")
	_run(s, Vector3.ZERO, 1.0)
	check(s.is_done, "done after the fade")
	await Engine.get_main_loop().process_frame
	await Engine.get_main_loop().process_frame
	check(not is_instance_valid(s), "the swarm is freed")
	host.free()


func test_detail_parts_and_one_light() -> void:
	# glow sprites, bodies and wings (three multimeshes), the gold threads and
	# the ground rings (two meshes), the spark dust and one light; no pack clip
	var s := _swarm()
	var kinds := []
	for c in s.get_children():
		kinds.append(c.get_class())
	kinds.sort()
	check(kinds == ["CPUParticles3D", "MeshInstance3D", "MeshInstance3D", "MultiMeshInstance3D", "MultiMeshInstance3D", "MultiMeshInstance3D", "OmniLight3D"], "children: %s" % str(kinds))
	# the threads are curves: each one follows its firefly's own path
	s.step(0.5, Vector3.ZERO)
	for i in 30:
		s.step(0.05, Vector3.ZERO)
	check(s._hist_n[0] >= 10, "a firefly keeps its recent path (%d points)" % s._hist_n[0])
	s.free()


func _rig(rank := 1) -> Dictionary:
	var g := FakeGame.new()
	var host := Node3D.new()
	Engine.get_main_loop().root.add_child(host)
	g.scene_root = host
	var c := FakeCombat.new()
	var stats := Stats.new()
	var sk := SkillsScript.new()
	sk.ranks["fireflies"] = rank
	var ps: Node = PlayerSkillsScript.new()
	ps.setup(g, stats, sk, c)
	return {"g": g, "c": c, "stats": stats, "sk": sk, "ps": ps, "host": host}


func _free_rig(r: Dictionary) -> void:
	r.ps.free()
	r.c.free()
	r.host.free()


func test_cast_dart_damage_and_dispersal_through_player_skills() -> void:
	var r := _rig(2)
	r.stats.chi = r.stats.max_chi()
	var ps: Node = r.ps
	var e := FakeEnemy.new()
	e.global_position = Vector3(5.0, 0.0, 0.0)
	r.c.hittables.append(e)
	ps._fireflies()
	check(is_instance_valid(ps._fly_fx), "the swarm exists")
	check(not r.sk.is_ready("fireflies"), "cooldown started")
	near(r.stats.chi, r.stats.max_chi() - 28.0, "28 chi spent")
	var dur: float = r.sk.v("fireflies", "duration")
	near(dur, 10.0, "rank 2 lasts 10 s")
	var swarm: Node3D = ps._fly_fx
	# a second at the child: the first dart goes out
	var t := 0.0
	while t < 2.5 and r.c.hits.is_empty():
		ps._tick_fireflies(DT)
		t += DT
	check(r.c.hits.size() == 1, "one hit lands (%d)" % r.c.hits.size())
	check(r.c.hits.size() > 0 and r.c.hits[0].center.distance_to(e.global_position) < 0.01, "on the enemy")
	check(r.c.hits.size() > 0 and absf(r.c.hits[0].dmg - 9.0) < 0.01, "rank 2 damage 9")
	check(t > 0.3, "the damage is not instant: a firefly had to fly there (%0.2f s)" % t)
	# at most about one hit a second, and only while the enemy is in range (8 m)
	var n_before: int = r.c.hits.size()
	for i in int(3.0 / DT):
		ps._tick_fireflies(DT)
	check(r.c.hits.size() >= n_before + 2 and r.c.hits.size() <= n_before + 4, "about one hit a second (%d more in 3 s)" % (r.c.hits.size() - n_before))
	# out of range: they only orbit
	e.global_position = Vector3(40.0, 0.0, 0.0)
	for i in int(2.0 / DT): # darts already in flight still land first
		ps._tick_fireflies(DT)
	var n_far: int = r.c.hits.size()
	for i in int(2.0 / DT):
		ps._tick_fireflies(DT)
	check(r.c.hits.size() == n_far, "no darts at an enemy out of range")
	check(swarm.busy_count() == 0, "so the swarm just orbits")
	# the end: everything is freed
	for i in int((dur + 3.0) / DT):
		ps._tick_fireflies(DT)
	await Engine.get_main_loop().process_frame
	await Engine.get_main_loop().process_frame
	check(not is_instance_valid(swarm), "the swarm is freed after the duration")
	check(r.host.get_child_count() == 0, "nothing left in the scene")
	_free_rig(r)


func test_a_dead_enemy_takes_no_hit_and_fainting_ends_the_swarm() -> void:
	var r := _rig(1)
	r.stats.chi = r.stats.max_chi()
	var ps: Node = r.ps
	var e := FakeEnemy.new()
	e.global_position = Vector3(4.0, 0.0, 0.0)
	r.c.hittables.append(e)
	ps._fireflies()
	for i in 80:
		ps._tick_fireflies(DT)
		e.alive = false # dies the moment the dart is on its way
	check(r.c.hits.is_empty(), "no hit on a dead enemy")
	var swarm: Node3D = ps._fly_fx
	r.stats.dead = true
	for i in int(2.0 / DT):
		ps._tick_fireflies(DT)
	await Engine.get_main_loop().process_frame
	await Engine.get_main_loop().process_frame
	check(not is_instance_valid(swarm), "fainting disperses the swarm")
	_free_rig(r)


func test_the_skill_text_says_what_it_does() -> void:
	var d: String = SkillsScript.DEFS.fireflies.desc
	check("soi sáng" in d and "kẻ địch" in d, "mentions the light and the enemies")
	check("dẫn đường" in d, "says it is not a guide")
