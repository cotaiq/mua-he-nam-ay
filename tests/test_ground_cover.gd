extends "res://tests/TestCase.gd"
# GroundCover (feet fix 2026-09-27): only the walkable triangles of a merged
# mesh become ray-only ground cover: flat, and lying on the ground (within
# MAX_ABOVE over it), whatever else the same mesh holds.

const GroundCover = preload("res://game/life/village/GroundCover.gd")


func _flat_ground(_x: float, _z: float) -> float:
	return 0.0


func _quad(y: float, x0: float, z0: float, size: float) -> PackedVector3Array:
	var a := Vector3(x0, y, z0)
	var b := Vector3(x0 + size, y, z0)
	var c := Vector3(x0 + size, y, z0 + size)
	var d := Vector3(x0, y, z0 + size)
	return PackedVector3Array([a, b, c, a, c, d])


func test_flat_road_in_a_merged_mesh_is_kept() -> void:
	# one merged "earth" mesh: a road 8 cm up, a raised plinth top 0.9 m up
	# and a wall: only the road's two triangles are walkable ground
	var faces := _quad(0.08, 0.0, 0.0, 4.0)
	faces.append_array(_quad(0.9, 10.0, 0.0, 2.0))
	faces.append_array(PackedVector3Array([Vector3(20, 0, 0), Vector3(20, 2, 0), Vector3(20, 2, 3)]))
	var out := PackedVector3Array()
	var n := GroundCover.walkable_faces(faces, Callable(self, "_flat_ground"), out)
	check(n == 2, "the road's 2 triangles are kept, the plinth top and the wall are not (got %d)" % n)
	check(out.size() == 6 and is_equal_approx(out[0].y, 0.08), "the kept faces are the road's, in place")


func test_either_winding_counts() -> void:
	var up := PackedVector3Array([Vector3(0, 0.05, 0), Vector3(1, 0.05, 0), Vector3(0, 0.05, 1)])
	var down := PackedVector3Array([Vector3(0, 0.05, 0), Vector3(0, 0.05, 1), Vector3(1, 0.05, 0)])
	var out := PackedVector3Array()
	check(GroundCover.walkable_faces(up, Callable(self, "_flat_ground"), out) == 1, "a face wound one way is walkable")
	check(GroundCover.walkable_faces(down, Callable(self, "_flat_ground"), out) == 1, "and the other way too (exported meshes wind both ways)")


func test_steep_faces_are_not_ground() -> void:
	var out := PackedVector3Array()
	# 80 degrees: normal.y = 0.17 < MIN_UP, a wall-like face
	var steep := PackedVector3Array([Vector3(0, 0, 0), Vector3(0.05, tan(deg_to_rad(80.0)) * 0.05, 0), Vector3(0, 0, 1)])
	check(GroundCover.walkable_faces(steep, Callable(self, "_flat_ground"), out) == 0, "an 80 degree face is not walkable")
	# 64 degrees: a kerb's rounded edge, normal.y = 0.44
	var edge := PackedVector3Array([Vector3(0, 0, 0), Vector3(0.05, tan(deg_to_rad(64.0)) * 0.05, 0), Vector3(0, 0, 1)])
	check(GroundCover.walkable_faces(edge, Callable(self, "_flat_ground"), out) == 1, "a kerb's 64 degree edge is")
	var wall := PackedVector3Array([Vector3(0, 0, 0), Vector3(0, 0.3, 0), Vector3(0, 0, 1)])
	check(GroundCover.walkable_faces(wall, Callable(self, "_flat_ground"), out) == 0, "nor a wall or a slab's rim")
	# 45 degrees: a kerb's or a stone's bevel, normal.y = 0.707
	var bevel := PackedVector3Array([Vector3(0, 0, 0), Vector3(0.1, 0.1, 0), Vector3(0, 0, 1)])
	check(GroundCover.walkable_faces(bevel, Callable(self, "_flat_ground"), out) == 1, "a 45 degree bevel is")
	var sliver := PackedVector3Array([Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(2, 0, 0)])
	check(GroundCover.walkable_faces(sliver, Callable(self, "_flat_ground"), out) == 0, "a degenerate face is skipped")


func test_height_is_measured_over_the_ground_under_each_corner() -> void:
	# a sloping ground 0.1 m per m: a flat face 0.3 m up at x = 0 is 0.3 over
	# the ground, the same face at x = 5 lies under it (0.3 - 0.5 = -0.2)
	var slope_ground := func(x: float, _z: float) -> float: return 0.1 * x
	var out := PackedVector3Array()
	check(GroundCover.walkable_faces(_quad(0.3, 0.0, 0.0, 1.0), slope_ground, out) == 2, "0.3 m over the ground is ground cover")
	check(GroundCover.walkable_faces(_quad(0.55, 0.0, 0.0, 0.4), slope_ground, out) == 0, "0.55 m over it is a table, not the ground")
	check(GroundCover.walkable_faces(_quad(0.3, 5.0, 0.0, 1.0), slope_ground, out) == 2, "a face a little under the ground is harmless and kept")
	check(GroundCover.walkable_faces(_quad(-1.5, 0.0, 0.0, 1.0), slope_ground, out) == 0, "a deep buried face is dropped")
	# a big yard face whose far corner lies over the canal's dip (ground -0.8 there)
	var dip := func(x: float, _z: float) -> float: return -0.8 if x > 25.0 else 0.0
	check(GroundCover.walkable_faces(_quad(0.27, 0.0, 0.0, 30.0), dip, out) == 2, "a yard running out over the canal's dip is kept")
	var deep_dip := func(x: float, _z: float) -> float: return -0.8 if x < 25.0 else 0.0
	check(GroundCover.walkable_faces(_quad(0.27, 0.0, 0.0, 30.0), deep_dip, out) == 2, "even with its middles over the dip (a corner on the ground)")
	check(GroundCover.walkable_faces(_quad(0.9, 0.0, 0.0, 30.0), dip, out) == 0, "but a big face 0.9 m up everywhere is not")
	# a huge merged road whose far corner lies under the mountain ground
	var mountain_edge := func(x: float, _z: float) -> float: return 12.0 if x > 50.0 else 0.0
	check(GroundCover.walkable_faces(_quad(0.08, 0.0, 0.0, 60.0), mountain_edge, out) == 2, "a road running under the mountain's edge is kept")
	# one corner of a big yard quad over a raised floor rect (the house
	# floor 0.35 m up): still kept (under the floor, never hit first)
	var floor_ground := func(x: float, _z: float) -> float: return 0.35 if x > 5.5 else 0.0
	check(GroundCover.walkable_faces(_quad(0.03, 0.0, 0.0, 6.0), floor_ground, out) == 2, "a yard running under the house floor is kept")


func test_material_filter() -> void:
	var water := Shader.new()
	var plant := Shader.new()
	var opaque := StandardMaterial3D.new()
	var glass := StandardMaterial3D.new()
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var wm := ShaderMaterial.new()
	wm.shader = water
	var pm := ShaderMaterial.new()
	pm.shader = plant
	var surface := ShaderMaterial.new()
	surface.shader = Shader.new()
	check(GroundCover.material_ok(opaque, water, plant), "an opaque material is ground")
	check(GroundCover.material_ok(surface, water, plant), "so is the realism surface shader")
	check(not GroundCover.material_ok(glass, water, plant), "glass is not")
	check(not GroundCover.material_ok(wm, water, plant), "water is not")
	check(not GroundCover.material_ok(pm, water, plant), "plants are not")


func test_node_filter() -> void:
	var root := Node3D.new()
	var village := Node3D.new()
	root.add_child(village)
	var road := MeshInstance3D.new()
	village.add_child(road)
	var paddy := Node3D.new()
	paddy.name = "Paddy"
	root.add_child(paddy)
	var soil := MeshInstance3D.new()
	paddy.add_child(soil)
	var bike := Node3D.new()
	bike.name = "Bicycle"
	root.add_child(bike)
	var frame := MeshInstance3D.new()
	bike.add_child(frame)
	var npc := CharacterBody3D.new()
	root.add_child(npc)
	var shoe := MeshInstance3D.new()
	npc.add_child(shoe)
	var mountain := Node3D.new()
	root.add_child(mountain)
	var chunk := MeshInstance3D.new()
	mountain.add_child(chunk)
	var pre: Array = GroundCover.SKIP_PREFIXES
	check(GroundCover.node_ok(road, root, [mountain], pre), "a village mesh is a candidate")
	check(not GroundCover.node_ok(soil, root, [mountain], pre), "the paddy's soft soil is not")
	check(not GroundCover.node_ok(frame, root, [mountain], pre), "a bicycle is not")
	check(not GroundCover.node_ok(shoe, root, [mountain], pre), "a moving body is not")
	check(not GroundCover.node_ok(chunk, root, [mountain], pre), "the mountain (its own heightfield) is not")
	root.free()
