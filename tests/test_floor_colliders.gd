extends "res://tests/TestCase.gd"
# tests/test_floor_colliders.gd — the R3 release gate. assets/floor_colliders.json
# is a COMMITTED bake artifact (tools/BakeFloorColliders.gd), and it used to be
# eaten by .gitignore's /assets/* rule: a fresh clone, the CI and the exported
# build had no file, FloorColliders.setup() printed "FLOOR COLLIDERS: none" and
# the fall-through-the-floor bug shipped again while dev machines stayed green.
# These tests pin the two things that must never drift silently:
#   1. the file is present on any checkout (it is tracked data, not a local asset);
#   2. it still holds the village's floors — fewer than MIN_BOXES boxes means a
#      stale, partial or wrong-window bake, not a shippable one.
# It runs everywhere (the file is tracked), so it is not in needs_assets.txt.
# If it goes red: run tools/BakeFloorColliders.gd, commit the JSON it writes.

const FILE := "res://assets/floor_colliders.json"
const MIN_BOXES := 600 # the R3 village bake measured 15/11: 623 boxes; a meaningful loss shows here long before 0


func _boxes() -> Array:
	if not FileAccess.file_exists(FILE):
		return []
	var data = JSON.parse_string(FileAccess.get_file_as_string(FILE))
	if not (data is Dictionary):
		return []
	return data.get("boxes", [])


func test_bake_artifact_is_committed() -> void:
	check(FileAccess.file_exists(FILE),
		"assets/floor_colliders.json is MISSING - it is a committed bake artifact, not a local asset: keep the '!/assets/floor_colliders.json' exception in .gitignore and 'git add' the file (without it the player falls through every raised floor, silently)")


func test_box_count_covers_the_village() -> void:
	var boxes := _boxes()
	check(boxes.size() >= MIN_BOXES,
		"floor_colliders.json holds %d boxes, under the %d floor - a stale, partial or wrong-window bake (the R3 village bake has 623); re-run tools/BakeFloorColliders.gd and commit the result" % [boxes.size(), MIN_BOXES])


func test_box_schema() -> void:
	var boxes := _boxes()
	check(not boxes.is_empty(), "floor_colliders.json has no boxes array to validate")
	var bad := 0
	for b in boxes:
		if not (b is Array) or b.size() != 6:
			bad += 1
			continue
		for v in b:
			if not (v is float or v is int):
				bad += 1
				break
	check(bad == 0,
		"%d of %d boxes are not [centre x,y,z, size x,y,z] numbers - the file is not the format FloorColliders.gd loads" % [bad, boxes.size()])
