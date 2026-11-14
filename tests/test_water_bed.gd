extends "res://tests/TestCase.gd"
# game/world/WaterBed.gd: the export's floor under the water is found and cut
# out cell by cell, and the new bed sinks toward the middle of the water.

const WaterBed = preload("res://game/world/WaterBed.gd")
const WaterBanks = preload("res://game/world/WaterBanks.gd")


func _water(x0: int, x1: int, z0: int, z1: int, y: float) -> Dictionary:
	var w := {}
	for i in range(x0, x1):
		for j in range(z0, z1):
			w[Vector2i(i, j)] = y
	return w


# A flat 8 x 8 m floor quad at height y, as two clockwise triangles.
func _floor(y: float) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for p in [Vector3(0, y, 0), Vector3(8, y, 0), Vector3(8, y, 8), Vector3(0, y, 0), Vector3(8, y, 8), Vector3(0, y, 8)]:
		st.set_normal(Vector3.UP)
		st.set_uv(Vector2(p.x, p.z))
		st.add_vertex(p)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	return mi


func _area(mi: MeshInstance3D, inside: Rect2) -> float:
	var arr := mi.mesh.surface_get_arrays(0)
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array(range(v.size()))
	var total := 0.0
	for t in idx.size() / 3:
		var a := v[idx[t * 3]]
		var b := v[idx[t * 3 + 1]]
		var c := v[idx[t * 3 + 2]]
		var cen := (a + b + c) / 3.0
		if inside.has_point(Vector2(cen.x, cen.z)):
			total += (b - a).cross(c - a).length() * 0.5
	return total


func test_floor_found_under_the_water_only() -> void:
	var mi := _floor(0.16)
	var w := _water(2, 5, 3, 5, 0.41) # a 3 x 2 m pool
	var fl := WaterBed.find_floor([mi], w)
	check(fl.size() == 6, "every wet cell gets its floor (%d)" % fl.size())
	near(float(fl[Vector2i(3, 4)]), 0.16, "the floor is the quad's height")
	var high := _floor(2.0)
	var dry := WaterBed.find_floor([high], w)
	check(dry.is_empty(), "a face far over the water is not its floor")
	high.free()
	mi.free()


func test_floor_cut_out_of_the_wet_cells() -> void:
	var mi := _floor(0.16)
	var w := _water(2, 5, 3, 5, 0.41)
	var fl := WaterBed.find_floor([mi], w)
	var cut := WaterBed.cut_mesh(mi, fl, w)
	check(cut > 0, "triangles were cut")
	near(_area(mi, Rect2(0, 0, 8, 8)), 64.0 - 6.0, "exactly the six wet square metres are gone", 0.01)
	near(_area(mi, Rect2(2.05, 3.05, 2.9, 1.9)), 0.0, "nothing is left under the pool")
	mi.free()


func test_bed_sinks_toward_the_middle() -> void:
	var wb = WaterBed.new()
	wb.water = _water(0, 9, 0, 9, 0.41)
	for k in wb.water:
		wb.floor_y[k] = 0.16
	wb.bed_heights()
	var edge := wb.height(0.05, 4.5)
	var mid := wb.height(4.5, 4.5)
	check(edge > mid + 0.4, "deeper in the middle than at the bank (%.2f vs %.2f)" % [edge, mid])
	check(mid >= 0.16 - WaterBed.DEEP * 1.25, "never deeper than DEEP (with its noise) below the old floor")
	check(edge <= 0.41 - WaterBed.UNDER + 0.001, "the bank edge stays under the surface")
	check(wb.height(20.0, 20.0) == -INF, "off the bed")
	wb.free()


func test_boxes_lowered_to_the_new_bed() -> void:
	var w := _water(0, 2, 0, 1, 0.41)
	var p := WaterBanks.split(Vector3(0, -0.5, 0), Vector3(2, 0.16, 1), w, 1.0, {Vector2i(0, 0): -0.3, Vector2i(1, 0): -0.2})
	var top := -INF
	for b in p:
		top = maxf(top, (b[1] as Vector3).y)
	check(top <= -0.2 + 0.001, "a box under the water ends at the new bed (%.2f)" % top)
