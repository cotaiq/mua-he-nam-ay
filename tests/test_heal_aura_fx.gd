extends "res://tests/TestCase.gd"
# VFX wave (STAR): Hào Quang Hồi Phục's look follows the child and keeps to its phases:
# strong for the 3 s heal, a faint reminder for the 10 s buff, gone when the buff ends.

const HealAuraFx = preload("res://game/vfx/HealAuraFx.gd")


func _root() -> Node:
	return (Engine.get_main_loop() as SceneTree).root


func test_follows_the_player_and_keeps_to_the_phases() -> void:
	if not _root().is_inside_tree():
		await (Engine.get_main_loop() as SceneTree).process_frame
	var who := Node3D.new()
	_root().add_child(who)
	who.global_position = Vector3(4.0, 1.0, -2.0)
	var fx: Node3D = HealAuraFx.start(_root(), who, 3.0, 10.0)
	fx._process(0.016)
	check(fx._rune.global_position.distance_to(Vector3(4.0, 1.0 + HealAuraFx.GROUND_LIFT, -2.0)) < 0.01, "the circle lies under the child")
	who.global_position = Vector3(9.0, 1.0, 5.0)
	fx._process(0.016)
	check(fx._rune.global_position.distance_to(Vector3(9.0, 1.0 + HealAuraFx.GROUND_LIFT, 5.0)) < 0.01, "and follows him")
	check(fx._column.global_position.distance_to(Vector3(9.0, 2.25, 5.0)) < 0.01, "the column too")
	for i in 60:
		fx._process(0.025) # 1.5 s
	check(fx.heal_k() > 0.95, "strong during the heal (%f)" % fx.heal_k())
	check(fx._column.visible, "the light column shows while healing")
	for i in 80:
		fx._process(0.05) # +4 s: 5.5 s
	check(fx.heal_k() < 0.01, "the heal look is gone after 3.8 s (%f)" % fx.heal_k())
	check(fx.buff_k() > 0.9 and not fx._column.visible, "only the faint buff look remains")
	var a: float = fx._glow_mat.albedo_color.a
	check(a < 0.12, "the buff glow on the child is subtle (%f)" % a)
	for i in 100:
		fx._process(0.05) # +5 s: 10.5 s
	check(fx.is_queued_for_deletion(), "removed when the buff ends")
	who.free()
	fx.free()
