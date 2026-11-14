extends SceneTree
# tools/meshy/ProbeHouse.gd — which collider or piece of furniture blocks the
# house routes (HouseBuilder's own boxes, like tests/test_house.gd; headless).

const HB = preload("res://game/life/village/HouseBuilder.gd")


func _init() -> void:
	var hb = HB.new()
	var root: Node3D = hb.build(null)
	var routes := {"chest": [HB.GATE] + HB.ROUTE_IN + HB.ROUTE_CHEST, "bed": [HB.GATE] + HB.ROUTE_IN + HB.ROUTE_BED, "up": HB.ROUTE_UP}
	for k in routes:
		var pts: Array = routes[k]
		for i in pts.size() - 1:
			var a: Vector3 = pts[i]
			var b: Vector3 = pts[i + 1]
			var steps := int(ceil(a.distance_to(b) / 0.1))
			for s in steps + 1:
				var p := a.lerp(b, float(s) / float(steps))
				for c in hb.colliders:
					if c.floor:
						continue
					var bs: Basis = c.b
					var ext: Vector3 = (bs.x.abs() * c.s.x + bs.y.abs() * c.s.y + bs.z.abs() * c.s.z) * 0.5
					if not bs.is_equal_approx(Basis()) and absf(bs.y.y) < 0.98:
						continue
					if c.c.y + ext.y < p.y + 0.25 or c.c.y - ext.y > p.y + 1.6:
						continue
					if absf(p.x - c.c.x) < ext.x + 0.32 and absf(p.z - c.c.z) < ext.z + 0.32:
						print("%s at %s: collider c=%s ext=%s" % [k, p, c.c, ext])
				for f in hb.furniture:
					var e: Vector3 = f.s * 0.5
					if f.c.y + e.y < p.y + 0.25 or f.c.y - e.y > p.y + 1.6:
						continue
					if absf(p.x - f.c.x) < e.x + 0.32 and absf(p.z - f.c.z) < e.z + 0.32:
						print("%s at %s: %s c=%s ext=%s" % [k, p, f.name, f.c, e])
	root.free()
	quit(0)
