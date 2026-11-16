extends "res://tests/TestCase.gd"
# RealismGrass against a grass mask whose loaded image has a different pixel
# grid than grass_mask.json's res — the stale .import remap that crashed
# VerifyGame on 2026-11-16: a re-baked 2048 png whose remap still pointed at
# the old 1024 .ctex loaded a 1024 image, the meta's res=2048 let every
# pixel test pass the bounds check and get_pixel() read out of the image
# once per clump until the engine died (signal 11).
#
# The `rig built` check that opens each test is the anti-false-green guard:
# a runtime error inside _rig (say _adopt_mask gone missing) aborts it with a
# null, and every later check would then error out unrecorded — the suite
# would stay green for the wrong reason. The guard turns that into a fail.

const RealismGrass = preload("res://RealismGrass.gd")


# The bits of `game` that _is_grass/_step_job touch: no mountains, flat ground.
class StubGame extends Node:
	var mountains = null


	func _ground_height(_x: float, _z: float) -> float:
		return 0.0


# A white mask of `img_res` pixels presented to the rig as a bake whose json
# claims `meta_res` (the rect is the real bake's: min (-170, -190), size 320).
func _rig(img_res: int, meta_res: int):
	var g = RealismGrass.new()
	g.game = StubGame.new()
	var img := Image.create(img_res, img_res, false, Image.FORMAT_L8)
	img.fill(Color.WHITE)
	g._adopt_mask({"min": [-170.0, -190.0], "size": 320.0, "res": meta_res}, img)
	return g


func _drop(g) -> void:
	if g == null:
		return
	g.game.free()
	g.free()


func test_the_pixel_grid_comes_from_the_image_not_the_meta() -> void:
	var g = _rig(1024, 2048) # the crash: a 1024 image where the meta said 2048
	check(g != null, "the rig adopts a mask image at all")
	if g != null:
		check(g.mask_res == 1024, "the grid is the image's own (%d), not the meta's 2048" % g.mask_res)
	_drop(g)


func test_stale_mask_positions_answer_within_bounds() -> void:
	var g = _rig(1024, 2048)
	check(g != null, "the rig adopts a mask image at all")
	if g != null:
		# z = 81.5 mapped to p_y = 1738 under the stale meta — past the 1024
		# image; the exact coordinates the VerifyGame run died on
		check(g._is_grass(6.0, 81.5), "the crash spot (p_y was 1738) reads as lawn again")
		check(g._is_grass(6.0, -100.0), "well inside the covered rect reads as lawn")
		check(not g._is_grass(6.0, 140.0), "outside the covered rect is never grass")
		check(not g._is_grass(-180.0, 0.0), "before the covered rect is never grass")
	_drop(g)


func test_a_chunk_over_the_stale_mask_places_its_clumps() -> void:
	var g = _rig(1024, 2048)
	check(g != null, "the rig adopts a mask image at all")
	if g != null:
		g.clump_mesh = g._build_clump()
		# chunk (0, 6) covers z 72..84, rows whose p_y was 1677..1752: every
		# clump fell out of bounds before, so the chunk built empty
		var node: Node3D = g._build_chunk(Vector2i(0, 6))
		var n: int = node.multimesh.instance_count if node.multimesh != null else 0
		check(n > 0, "the crash rows place their clumps again (%d)" % n)
		node.free()
	_drop(g)


func test_a_healthy_mask_keeps_the_same_world_rect() -> void:
	var g = _rig(2048, 2048) # the normal case: image and meta agree
	check(g != null, "the rig adopts a mask image at all")
	if g != null:
		check(g.mask_res == 2048, "an agreeing meta keeps its grid (%d)" % g.mask_res)
		check(g._is_grass(6.0, 81.5), "the same lawn spot is grass at the baked res")
		check(not g._is_grass(6.0, 140.0), "outside the covered rect is never grass")
	_drop(g)
