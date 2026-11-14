extends Node3D
# game/life/PropColliders.gd — solid props the imported village never got a
# collider for (the stone benches in the school yard let a pupil's legs
# through, so did the shop counters, the manor's cupboards ...). The list is
# baked by tools/AuditCollision.gd --bake into assets/prop_colliders.json: for
# every solid piece of every village mesh (found by walking each mesh's
# connected triangles) nothing touched, a box: the piece's own bounds if it
# is 0.45 m tall or more, or, for table-height slabs (bench tops, counters),
# a box from the ground up to the slab's top.

const FILE := "res://assets/prop_colliders.json"

var count := 0


func setup(g) -> Node3D:
	name = "PropColliders"
	if not FileAccess.file_exists(FILE):
		return self
	var data = JSON.parse_string(FileAccess.get_file_as_string(FILE))
	if not (data is Dictionary):
		return self
	var body := StaticBody3D.new()
	body.name = "Prop colliders"
	add_child(body)
	for b in data.get("boxes", []):
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(float(b[3]), float(b[4]), float(b[5]))
		cs.shape = box
		cs.position = Vector3(float(b[0]), float(b[1]), float(b[2]))
		body.add_child(cs)
		count += 1
	print("PROP COLLIDERS: %d boxes" % count)
	return self
