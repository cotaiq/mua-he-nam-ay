extends Node3D
# game/life/village/FloorColliders.gd — REAL colliders for the raised floors
# the meshes draw (R3, Sếp's wave 2, 15/11): the village shops' paved fronts,
# the school yard, the bus-stop slabs — every drawn floor that used to let the
# capsule fall through to the terrain under it, because physics had nothing to
# stand on and no height function may be hand-fed coordinates (Sếp's ruling).
#
# The boxes are baked from the meshes' own faces by tools/BakeFloorColliders.gd
# into assets/floor_colliders.json ([centre x,y,z, size x,y,z] — the same
# format as prop_colliders.json): one top-level StaticBody3D, one BoxShape3D
# per merged floor patch, the box's top at the floor face and its bottom sunk
# to the terrain below. move_and_slide does the rest: the player, the NPCs
# and _try_step_up all get a real floor for free.
#
# --no-floor-colliders (engine args) leaves the boxes out — the escape hatch
# for A/B-ing the old behaviour.

const FILE := "res://assets/floor_colliders.json"

var count := 0


# The boxes as [x0, z0, x1, z1, top] rects, for GroundCover (Pha 2): the faces
# already lifted into solid boxes leave the ray-only layer 19 to the rest of
# the drawn ground.
static func read_boxes() -> Array:
	if not FileAccess.file_exists(FILE):
		return []
	var data = JSON.parse_string(FileAccess.get_file_as_string(FILE))
	if not (data is Dictionary):
		return []
	var out: Array = []
	for b in data.get("boxes", []):
		var cx := float(b[0])
		var cy := float(b[1])
		var cz := float(b[2])
		var sx := float(b[3])
		var sy := float(b[4])
		var sz := float(b[5])
		out.append([cx - sx * 0.5, cz - sz * 0.5, cx + sx * 0.5, cz + sz * 0.5, cy + sy * 0.5])
	return out


func setup(g) -> Node3D:
	name = "FloorColliders"
	if "--no-floor-colliders" in OS.get_cmdline_user_args() or "--no-floor-colliders" in OS.get_cmdline_args():
		print("FLOOR COLLIDERS: off (--no-floor-colliders)")
		return self
	if not FileAccess.file_exists(FILE):
		print("FLOOR COLLIDERS: none (no %s)" % FILE)
		return self
	var data = JSON.parse_string(FileAccess.get_file_as_string(FILE))
	if not (data is Dictionary):
		return self
	var body := StaticBody3D.new()
	body.name = "Floor colliders"
	add_child(body)
	for b in data.get("boxes", []):
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(float(b[3]), float(b[4]), float(b[5]))
		cs.shape = box
		cs.position = Vector3(float(b[0]), float(b[1]), float(b[2]))
		body.add_child(cs)
		count += 1
	print("FLOOR COLLIDERS: %d boxes" % count)
	return self
