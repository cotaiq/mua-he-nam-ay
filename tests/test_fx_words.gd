extends "res://tests/TestCase.gd"
# Plan 5 Task P5: comic words instead of damage numbers, confetti on finishers,
# and the faint pouch landing on the ground (not where the player was flying).

const SubdueRules = preload("res://game/core/SubdueRules.gd")
const FxScript = preload("res://game/Fx.gd")
const CombatScript = preload("res://game/Combat.gd")


class FakeStats:
	extends RefCounted
	signal died
	var dead := false


class FakeGame:
	extends Node
	var player := Node3D.new()

	func _ground_height(_x: float, _z: float, _ref_y: float = 0.0) -> float:
		return 1.5


func test_word_for_every_tag() -> void:
	for tags: Dictionary in [{}, {"stick": true}, {"energy": true}, {"stone": true}, {"crit": true}]:
		for s in 12:
			check(SubdueRules.word(tags, s) != "", "word for %s seed %d is empty" % [str(tags), s])


func test_fx_has_confetti() -> void:
	var fx = FxScript.new()
	check(fx.has_method("confetti"), "Fx.confetti exists")
	fx.confetti(Vector3.ZERO) # no game yet: must be a safe no-op
	fx.free()


func test_confetti_pool_and_pieces() -> void:
	check(FxScript.CONFETTI_POOL == 4, "confetti pool is 4")
	check(FxScript.CONFETTI_PIECES == 40, "40 paper pieces")
	check(FxScript.CONFETTI_COLORS.size() == 5, "five paper colours")


func test_pouch_snaps_to_ground() -> void:
	var g := FakeGame.new()
	var combat = CombatScript.new()
	combat.game = g
	check(combat.has_method("_pouch_pos"), "Combat._pouch_pos exists")
	var p: Vector3 = combat._pouch_pos(Vector3(3.0, 40.0, -7.0))
	near(p.x, 3.0, "x kept")
	near(p.z, -7.0, "z kept")
	near(p.y, 1.5, "y snapped to the ground under a flying player")
	combat.free()
	g.player.free()
	g.free()
