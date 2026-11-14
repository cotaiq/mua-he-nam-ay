extends "res://tests/TestCase.gd"
# Plan 5b V3: the finishing hit on a crook (camera shake, slow motion, the
# crook flying into a soft spot). Nothing here needs a SceneTree.

const Finisher = preload("res://game/combat_fx/Finisher.gd")
const SoftLanding = preload("res://game/combat_fx/SoftLanding.gd")
const HouseBuilder = preload("res://game/life/village/HouseBuilder.gd")
const Police = preload("res://game/life/village/Police.gd")
const EnemyScript = preload("res://game/Enemy.gd")


class FakeDressing:
	extends RefCounted
	var water_from_x := 5.0

	func is_water(x: float, _z: float) -> bool:
		return x >= water_from_x


class FakeFishing:
	extends RefCounted
	var offset := 0.5 # surface = ground + offset

	func water_height(_x: float, _z: float) -> float:
		return 2.0 + offset


class FakeGame:
	extends RefCounted
	var valley_dressing = FakeDressing.new()
	var home = null
	var camera: Camera3D = null
	var player = null
	var fishing = null
	var blocked := false

	func soft_ray_blocked(_a: Vector3, _b: Vector3) -> bool:
		return blocked

	func _ground_height(_x: float, _z: float, _ref: float = 0.0) -> float:
		return 2.0


class PausedFinisher:
	extends "res://game/combat_fx/Finisher.gd"

	func _is_paused() -> bool:
		return true


class FakeEnemy:
	extends Node3D
	var visual := Node3D.new()
	var state := 0
	var stars := 0

	func _init() -> void:
		add_child(visual)

	func _show_stars(on: bool) -> void:
		stars += 1 if on else -1


func _fresh(game) -> Node:
	var f = Finisher.new()
	f.game = game
	return f


func test_slow_motion_returns_to_normal() -> void:
	var f = _fresh(FakeGame.new())
	check(f.play(Vector3.ZERO, 1.0), "plays outside a pause")
	near(Engine.time_scale, Finisher.SLOW_SCALE, "slow motion is on")
	check(Finisher.SLOW_SCALE >= 0.35, "never slower than 0.35")
	f._end_slow()
	near(Engine.time_scale, 1.0, "time scale restored")
	f.free()
	Engine.time_scale = 1.0


func test_time_scale_restored_when_freed_mid_slow_motion() -> void:
	var f = _fresh(FakeGame.new())
	f.play(Vector3.ZERO, 1.0)
	f.free()
	near(Engine.time_scale, 1.0, "freeing the node gives the clock back")
	Engine.time_scale = 1.0


func test_paused_game_is_left_alone() -> void:
	var f = PausedFinisher.new()
	f.game = FakeGame.new()
	check(not f.play(Vector3.ZERO, 1.0), "refuses while paused")
	near(Engine.time_scale, 1.0, "time scale untouched")
	f.free()


func test_second_call_extends_and_does_not_nest() -> void:
	var f = _fresh(FakeGame.new())
	f.play(Vector3.ZERO, 1.0)
	var first_end: int = f._slow_end_ms
	f._slow_end_ms -= 200 # pretend some time went by
	f.play(Vector3.ZERO, 1.0)
	check(f._slow_end_ms > first_end - 200, "second call pushes the end out")
	near(Engine.time_scale, Finisher.SLOW_SCALE, "still one level, not squared")
	f._end_slow()
	near(Engine.time_scale, 1.0, "one end call is enough")
	f.free()
	Engine.time_scale = 1.0


func test_camera_shake_returns_to_zero() -> void:
	var g := FakeGame.new()
	g.camera = Camera3D.new()
	var f = _fresh(g)
	f.play(Vector3.ZERO, 1.0)
	f._tick_shake(0.05)
	check(absf(g.camera.h_offset) <= 0.12 + 0.0001 and absf(g.camera.v_offset) <= 0.12 + 0.0001, "offset within 0.12 m")
	f._tick_shake(1.0)
	near(g.camera.h_offset, 0.0, "h_offset back to 0")
	near(g.camera.v_offset, 0.0, "v_offset back to 0")
	f._end_slow()
	f.free()
	g.camera.free()
	Engine.time_scale = 1.0


func test_soft_landing_finds_water() -> void:
	var g := FakeGame.new()
	var r := SoftLanding.find(g, Vector3(0.0, 2.0, 0.0), Vector3(1.0, 0.0, 0.0))
	check(not r.is_empty(), "water 5 m ahead is found")
	check(str(r.get("kind")) == "ao", "kind is ao")
	check((r.pos as Vector3).x >= 5.0, "lands in the water")
	near((r.pos as Vector3).y, 2.0, "on the ground height")


func test_soft_landing_nothing_within_range() -> void:
	var g := FakeGame.new()
	g.valley_dressing.water_from_x = 50.0
	check(SoftLanding.find(g, Vector3.ZERO, Vector3(1.0, 0.0, 0.0)).is_empty(), "water 50 m away is out of reach")
	check(SoftLanding.find(g, Vector3.ZERO, Vector3(-1.0, 0.0, 0.0)).is_empty(), "wrong direction finds nothing")
	g.valley_dressing = null
	check(SoftLanding.find(g, Vector3.ZERO, Vector3(1.0, 0.0, 0.0)).is_empty(), "no water map, no result")


func test_water_landing_is_just_inside_the_edge() -> void:
	var g := FakeGame.new()
	g.valley_dressing.water_from_x = 5.3
	var r := SoftLanding.find(g, Vector3(0.0, 2.0, 0.0), Vector3(1.0, 0.0, 0.0))
	check(str(r.get("kind")) == "ao", "found")
	var inside: float = (r.pos as Vector3).x - 5.3
	check(inside >= -0.01 and inside <= 0.6, "at most 0.6 m past the edge (%.2f)" % inside)


func test_landing_through_a_wall_or_railing_is_rejected() -> void:
	var g := FakeGame.new()
	g.blocked = true
	check(SoftLanding.find(g, Vector3(0.0, 2.0, 0.0), Vector3(1.0, 0.0, 0.0)).is_empty(), "a blocked path finds nothing")
	g.blocked = false
	check(not SoftLanding.find(g, Vector3(0.0, 2.0, 0.0), Vector3(1.0, 0.0, 0.0)).is_empty(), "clear path lands")


func test_deep_water_deck_and_slivers_are_rejected() -> void:
	var g := FakeGame.new()
	g.fishing = FakeFishing.new()
	var r := SoftLanding.find(g, Vector3(0.0, 2.0, 0.0), Vector3(1.0, 0.0, 0.0))
	check(str(r.get("kind")) == "ao", "shallow water 0.5 m deep is fine")
	near(float(r.surface), 2.5, "the surface height comes with it")
	g.fishing.offset = 3.0
	check(SoftLanding.find(g, Vector3(0.0, 2.0, 0.0), Vector3(1.0, 0.0, 0.0)).is_empty(), "3 m deep is rejected")
	g.fishing.offset = -0.5
	check(SoftLanding.find(g, Vector3(0.0, 2.0, 0.0), Vector3(1.0, 0.0, 0.0)).is_empty(), "water under a deck or culvert road is rejected")
	g.fishing = null
	g.valley_dressing = FakeSliver.new()
	check(SoftLanding.find(g, Vector3(0.0, 2.0, 0.0), Vector3(1.0, 0.0, 0.0)).is_empty(), "a one-cell sliver is not a pond")


class FakeSliver:
	extends RefCounted

	func is_water(x: float, _z: float) -> bool:
		return x >= 5.0 and x < 5.8


func test_soft_landing_finds_the_home_haystack() -> void:
	var g := FakeGame.new()
	g.valley_dressing = null
	g.home = Node3D.new()
	var hay := SoftLanding.haystack_centre()
	check(hay.is_equal_approx(HouseBuilder.haystack_centre()), "the haystack position comes from HouseBuilder")
	var from := hay + Vector3(-8.0, 0.0, 0.0)
	var r := SoftLanding.find(g, from, Vector3(1.0, 0.0, 0.0))
	check(str(r.get("kind")) == "rom", "haystack found ahead")
	check(Vector2((r.pos as Vector3).x - hay.x, (r.pos as Vector3).z - hay.z).length() < 2.5, "lands beside the stack")
	check(SoftLanding.find(g, from, Vector3(-1.0, 0.0, 0.0)).is_empty(), "not behind the thrower")
	g.home.free()


func test_flight_arc_peaks_at_three_metres_and_ends_on_the_ground() -> void:
	near(Finisher.arc_height(0.0, 3.0), 0.0, "starts at 0")
	near(Finisher.arc_height(0.5, 3.0), 3.0, "peak 3 m mid-way")
	near(Finisher.arc_height(1.0, 3.0), 0.0, "ends at 0")


func test_launch_puts_the_crook_at_the_landing_point() -> void:
	var f = _fresh(FakeGame.new())
	var e := FakeEnemy.new()
	e.position = Vector3(0.0, 2.0, 0.0)
	var target := {"pos": Vector3(7.0, 1.5, 0.0), "kind": "ao"}
	f.launch(e, target)
	check(e.position.is_equal_approx(Vector3(7.0, 1.5, 0.0)), "logical position is the landing point at once")
	check(e.visual.position.length() > 6.0, "visual still starts back at the thrower")
	f._step_fly(0.45)
	check(e.visual.position.y > 1.0, "mid-flight the visual is up in the air")
	f._step_fly(1.0)
	check(e.visual.position.length() < 0.001, "visual settled on the enemy")
	check(f._flights.is_empty(), "flight finished")
	f.free()
	e.free()


# ---- the crook must still be tieable after the flight (final review I1)

class FakeFx:
	extends RefCounted
	var splashes := []

	func splash(pos: Vector3, _k := 1.0) -> void:
		splashes.append(pos)

	func burst(_a, _b = null, _c = 1.0) -> void:
		pass

	func dust(_a, _b = 1.0) -> void:
		pass


class DazedCrook:
	extends Node3D
	var visual := Node3D.new()
	var state := int(EnemyScript.State.STUNNED)
	var state_time := 6.5
	var outcome := "arrest"

	func _init() -> void:
		add_child(visual)

	func _show_stars(_on: bool) -> void:
		pass


class TieGame:
	extends FakeGame
	var enemies = null
	var fx = FakeFx.new()


class EnemyList:
	extends RefCounted
	var enemies := []


func test_daze_clock_restarts_and_the_tie_prompt_shows_from_the_bank() -> void:
	var g := TieGame.new()
	g.valley_dressing.water_from_x = 5.0
	var crook := DazedCrook.new()
	crook.position = Vector3(0.0, 2.0, 0.0)
	var player := Node3D.new()
	g.player = player
	g.enemies = EnemyList.new()
	g.enemies.enemies = [crook]
	var f = _fresh(g)
	var soft := SoftLanding.find(g, crook.position, Vector3(1.0, 0.0, 0.0))
	check(str(soft.get("kind")) == "ao", "there is water to land in")
	f.launch(crook, soft)
	f._step_fly(0.5)
	f._step_fly(1.0)
	check(f._flights.is_empty(), "landed")
	near(crook.state_time, 0.0, "the 8 s daze clock starts over at the landing")
	# the player stands on the bank (the last dry cell before the water)
	player.position = Vector3(4.9, 2.0, 0.0)
	var police = Police.new()
	police.setup(g)
	check(police.prompt() == "E · Trói lại", "the tie prompt shows for a player on the bank (%s)" % police.prompt())
	check(g.fx.splashes.size() == 1, "one splash")
	if g.fx.splashes.size() == 1:
		near((g.fx.splashes[0] as Vector3).y, 2.0, "at the ground here (no surface data)")
	police.free()
	f.free()
	crook.free()
	player.free()


func test_splash_is_at_the_water_surface_not_the_bed() -> void:
	var g := TieGame.new()
	g.valley_dressing.water_from_x = 5.0
	g.fishing = FakeFishing.new() # surface 2.5, ground 2.0
	var crook := DazedCrook.new()
	crook.position = Vector3(0.0, 2.0, 0.0)
	var f = _fresh(g)
	var soft := SoftLanding.find(g, crook.position, Vector3(1.0, 0.0, 0.0))
	f.launch(crook, soft)
	f._step_fly(2.0)
	check(g.fx.splashes.size() == 1, "one splash")
	if g.fx.splashes.size() == 1:
		near((g.fx.splashes[0] as Vector3).y, 2.5, "the splash plays at the surface")
	f.free()
	crook.free()


# ---- VFX polish: the landing settle, straw, and the soft hit flash

class StrawFx:
	extends FakeFx
	var straws := []
	var dusts := 0

	func straw(pos: Vector3, _k := 1.0) -> void:
		straws.append(pos)

	func dust(_a, _b = 1.0) -> void:
		dusts += 1


class StrawGame:
	extends FakeGame
	var fx = StrawFx.new()


func test_settle_offset_dips_and_returns_to_zero() -> void:
	near(Finisher.settle_offset(0.0, 0.3), 0.0, "starts at rest")
	near(Finisher.settle_offset(1.0, 0.3), 0.0, "ends at rest")
	var peak := 0.0
	for i in 21:
		peak = maxf(peak, Finisher.settle_offset(float(i) / 20.0, 0.3))
	near(peak, 0.3, "reaches the full dip", 0.01)
	check(Finisher.settle_offset(0.2, 0.3) > Finisher.settle_offset(0.8, 0.3), "down fast, up slowly")


func test_dip_never_goes_through_the_bed() -> void:
	near(Finisher.dip_for("ao", 0.2), 0.09, "shallow water: 45% of the depth")
	near(Finisher.dip_for("ao", 3.0), Finisher.WATER_DIP, "deep water: capped")
	near(Finisher.dip_for("ao", 0.0), 0.0, "no depth, no dip")
	near(Finisher.dip_for("rom"), Finisher.STRAW_DIP, "straw takes the body in")
	near(Finisher.dip_for(""), 0.0, "dust only: no dip")


func test_water_landing_dips_the_body_then_settles() -> void:
	var g := TieGame.new()
	g.valley_dressing.water_from_x = 5.0
	g.fishing = FakeFishing.new() # surface 2.5 over ground 2.0: depth 0.5
	var crook := DazedCrook.new()
	crook.position = Vector3(0.0, 2.0, 0.0)
	var f = _fresh(g)
	var soft := SoftLanding.find(g, crook.position, Vector3(1.0, 0.0, 0.0))
	f.launch(crook, soft)
	f._step_fly(2.0)
	check(f._settles.size() == 1, "a settle started at touchdown")
	f._step_settle(Finisher.SETTLE_TIME * 0.22)
	check(crook.visual.position.y < -0.1 and crook.visual.position.y >= -Finisher.WATER_DIP - 0.001, "it has sunk a little (%.3f)" % crook.visual.position.y)
	f._step_settle(Finisher.SETTLE_TIME)
	near(crook.visual.position.y, 0.0, "and is back up afterwards")
	check(f._settles.is_empty(), "settle finished")
	f.free()
	crook.free()


func test_haystack_landing_throws_straw_and_sinks() -> void:
	var g := StrawGame.new()
	var crook := DazedCrook.new()
	var f = _fresh(g)
	f._land(crook, Vector3(3.0, 1.0, 0.0), "rom")
	check(g.fx.straws.size() == 1, "loose straw thrown")
	check(g.fx.dusts == 0, "straw replaces the plain dust when Fx has it")
	check(f._settles.size() == 1 and absf(float(f._settles[0].dip) - Finisher.STRAW_DIP) < 0.001, "the body half-sinks into the pile")
	f.free()
	crook.free()


func test_fx_burst_is_small_soft_and_short() -> void:
	var Fx = preload("res://game/Fx.gd")
	check(Fx.BURST_ALPHA <= 0.6, "additive flash at most 60 percent opaque (%.2f)" % Fx.BURST_ALPHA)
	check(Fx.BURST_SIZE * 1.3 * 1.4 < 1.0, "even the biggest hit flash stays under a metre (%.2f)" % (Fx.BURST_SIZE * 1.3 * 1.4))
	var root := Node3D.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(root)
	var gm := FxHost.new()
	gm.scene_root = root
	var fx = Fx.new()
	root.add_child(fx)
	fx.setup(gm)
	await (Engine.get_main_loop() as SceneTree).process_frame # the host root is in the tree only after a frame
	fx.burst(Vector3.ZERO, Color(1.0, 0.85, 0.55), 1.3)
	var e: Dictionary = fx._active[0]
	check(float(e.life) < 0.25, "a few frames: %.2f s" % float(e.life))
	fx._process(0.0)
	check((e.mat as StandardMaterial3D).albedo_color.a <= Fx.BURST_ALPHA + 0.001, "starts translucent")
	# a splash starts three ripples; the later two wait before they show
	fx.splash(Vector3(1.0, 0.0, 1.0), 1.6)
	var waiting := 0
	var shown := 0
	for r: Dictionary in fx._active:
		if r.kind == "ring":
			if float(r.t) < 0.0:
				waiting += 1
				check(not (r.node as MeshInstance3D).visible, "a delayed ripple is hidden")
			else:
				shown += 1
	check(shown == 1 and waiting == 2, "three ripples, staggered (%d now, %d waiting)" % [shown, waiting])
	fx.straw(Vector3(2.0, 0.0, 2.0), 1.4)
	check(fx._straw.size() == Fx.STRAW_POOL and fx._spray.size() == Fx.SPRAY_POOL, "straw and spray pools exist")
	check((fx._straw[0] as CPUParticles3D).emitting or (fx._straw[1] as CPUParticles3D).emitting, "straw is thrown")
	fx._process(1.0)
	check(fx._active.is_empty(), "everything finishes")
	root.queue_free()
	gm.free()


class FxHost:
	extends Node
	var scene_root: Node3D
