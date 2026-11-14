extends RefCounted
# game/world/AreaClear.gd — takes the scene's instanced plants (village tree
# crowns and trunks, the valley forest, the mountain shrubs, ferns and tufts,
# the scattered bushes) out of an area, the way Transit clears its verges: an
# instance standing in the zone is scaled to nothing. Used by the archery range
# and the paintball field so no crown hangs over the targets or fills the
# camera behind the player. Streamed systems take the zone themselves
# (WorldFlora.keep_clear); the realism grass is left (a mown field is fine).
#
# zone = [centre: Vector2, forward: Vector2, half: Vector2 (along, across)]

const SKIP_NAMES := ["Realism grass", "Bụi nắng"]


static func inside(zone: Array, x: float, z: float) -> bool:
	var d := Vector2(x, z) - (zone[0] as Vector2)
	var f: Vector2 = zone[1]
	var h: Vector2 = zone[2]
	return absf(d.dot(f)) <= h.x and absf(d.dot(Vector2(-f.y, f.x))) <= h.y


# Hides every instance of every MultiMeshInstance3D under `root` (except the
# `keep` subtrees) whose origin is in `zone`. Returns how many were hidden.
static func clear(root: Node, zone: Array, keep: Array = []) -> int:
	if root == null:
		return 0
	var c: Vector2 = zone[0]
	var reach := (zone[2] as Vector2).length()
	var hidden := 0
	for node in root.find_children("", "MultiMeshInstance3D", true, false):
		var mmi := node as MultiMeshInstance3D
		var mm := mmi.multimesh
		if mm == null or mm.mesh == null or _kept(mmi, keep):
			continue
		var gx := mmi.global_transform
		var ab: AABB = gx * mmi.get_aabb()
		if ab.end.x < c.x - reach or ab.position.x > c.x + reach or ab.end.z < c.y - reach or ab.position.z > c.y + reach:
			continue
		var xfs: Array = mmi.get_meta("instance_xf", [])
		var from_meta := xfs.size() == mm.instance_count
		for i in mm.instance_count:
			var lx: Transform3D = xfs[i] if from_meta else mm.get_instance_transform(i)
			if lx.basis.get_scale().x < 0.001:
				continue
			var o := (gx * lx).origin
			if inside(zone, o.x, o.z):
				mm.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * 0.0001), lx.origin))
				hidden += 1
	return hidden


static func _kept(n: Node, keep: Array) -> bool:
	var p := n
	while p != null:
		if str(p.name) in SKIP_NAMES:
			return true
		for k in keep:
			if p == k:
				return true
		p = p.get_parent()
	return false
