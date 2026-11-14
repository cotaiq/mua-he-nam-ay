extends "res://tests/TestCase.gd"

const META := "res://assets/cave2/floor1_meta.json"
const BIN := "res://assets/cave2/floor1_mesh.bin"


func _meta() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(META))


func _map(name: String, m: Dictionary) -> PackedFloat32Array:
	var bytes := FileAccess.get_file_as_bytes(BIN)
	var n: int = int(m.map.nx) * int(m.map.nz)
	var off := int(m.offsets[name])
	return bytes.slice(off, off + n * 4).to_float32_array()


func _at(arr: PackedFloat32Array, m: Dictionary, x: float, z: float) -> float:
	var i := int(round((x - float(m.map.x0)) / float(m.map.res)))
	var k := int(round((z - float(m.map.z0)) / float(m.map.res)))
	return arr[k * int(m.map.nx) + i]


func test_files_and_counts() -> void:
	check(FileAccess.file_exists(META) and FileAccess.file_exists(BIN), "baked files exist (run python tools/gen_secret_cave.py)")
	var m := _meta()
	check(int(m.counts.verts) > 2000 and int(m.counts.tris) > 4000, "a real mesh")
	check(float(m.min_cover) >= 5.0, "at least 5 m of rock over the roof (%s)" % m.min_cover)


func test_rooms_have_floor_and_depth() -> void:
	var m := _meta()
	var fl := _map("floor", m)
	var dp := _map("depth", m)
	for r in m.rooms:
		var f := _at(fl, m, float(r.c[0]), float(r.c[1]))
		check(not is_nan(f) and absf(f - float(r.floor)) < 0.3, "%s floor %.2f ~ %.2f" % [r.id, f, float(r.floor)])
		check(not is_nan(_at(dp, m, float(r.c[0]), float(r.c[1]))), "%s reachable from the mouth" % r.id)


func test_anchors_are_inside() -> void:
	var m := _meta()
	var fl := _map("floor", m)
	for c in m.anchors.chests:
		var f := _at(fl, m, float(c.p[0]), float(c.p[2]))
		check(not is_nan(f) and absf(f - float(c.p[1])) < 0.5, "chest %s on the floor" % c.id)
	for t in m.anchors.traps:
		check(not is_nan(_at(fl, m, float(t.trigger[0]), float(t.trigger[2]))), "trap %s inside" % t.id)


func test_stays_clear_of_hang_doi() -> void:
	var m := _meta()
	var fl := _map("floor", m)
	var nx := int(m.map.nx)
	var deepest := 0.0
	for k in int(m.map.nz):
		var z := float(m.map.z0) + k * float(m.map.res)
		for i in nx:
			if not is_nan(fl[k * nx + i]):
				deepest = minf(deepest, z)
	check(deepest >= -285.0, "cave reaches z %.1f (limit -285)" % deepest)

# A 0.9 x 0.6 m chest must clear the wall: no non-floor map cell within 0.75 m
# of the chest anchor (c4 in the bats' room stays where it is, by ruling).
func test_chests_clear_the_walls() -> void:
	var m := _meta()
	var fl := _map("floor", m)
	for c in m.anchors.chests:
		if String(c.id) == "c4":
			continue
		var worst := INF
		for dz in range(-3, 4):
			for dx in range(-3, 4):
				var x := float(c.p[0]) + dx * 0.25
				var z := float(c.p[2]) + dz * 0.25
				if is_nan(_at(fl, m, x, z)):
					worst = minf(worst, Vector2(dx, dz).length() * 0.25)
		check(worst >= 0.75, "chest %s is %.2f m from the nearest wall cell" % [c.id, worst])
