extends SceneTree
# tools/meshy/ProbeCar.gd [names] — a Meshy car's kit as Vehicles builds it
# (headless): the fitted body's bounds, each wheel piece and the hull boxes,
# and whether the boxes stay inside the body's bounds and cover its footprint.

const MeshyFit = preload("res://game/world/MeshyFit.gd")
const Vehicles = preload("res://game/life/vehicles/Vehicles.gd")


func _init() -> void:
	var names: Array = Array(OS.get_cmdline_user_args())
	if names.is_empty():
		names = ["sedan"]
	var veh = Vehicles.new()
	for n in names:
		var k: Dictionary = veh._meshy_kit(String(n))
		var bb: AABB = MeshyFit.fitted(String(n)).aabb
		print("%s body %s size %s half_w %.2f half_len %.2f wheel_r %.3f wheelbase %.2f" % [n, bb.position, bb.size, k.half_w, k.half_len, k.wheel_r, k.wheelbase])
		for w: Dictionary in k.wheels:
			print("  wheel at %s" % w.pos)
		var lo := Vector3(INF, INF, INF)
		var hi := -lo
		for h: Array in k.hull:
			var c: Vector3 = h[0]
			var s: Vector3 = h[1]
			lo = lo.min(c - s * 0.5)
			hi = hi.max(c + s * 0.5)
			print("  hull %s %s" % [c, s])
		print("  hull bounds %s..%s vs body %s..%s" % [lo, hi, bb.position, bb.end])
	veh.free()
	quit(0)
