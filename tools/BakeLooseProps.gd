extends "res://tools/CaptureWorld.gd"
# Finds the loose objects inside the village's merged meshes (jars, baskets,
# stools, chairs, buckets, crates, pots ...) so game/world/LooseProps.gd can cut
# them out at start and let the techniques knock them over or break them.
# Each mesh surface is split into connected pieces (welded vertices), touching
# pieces are grouped into objects, and an object is kept when it is small
# (0.18-1.8 m across, 0.15-1.6 m tall) and stands on the ground or a floor.
# Writes assets/loose_props.json: {path, s (surface), tris (triangle numbers),
# c (centre), size}.
#   godot --headless --path D:/game --script res://tools/BakeLooseProps.gd -- --fresh

const SKIP := ["Home_House", "LifeRoot", "Lily", "SummerRoot", "Person", "Player", "Bird", "Cloud", "Fish", "Bee", "Collision", "Mountain", "Kite", "Wild_", "Rat_", "Dog", "Buffalo", "Bicycle", "Transit", "Power", "Railway", "Field", "GroundCover", "Label", "Sign", "Summit", "Races", "Tán cây", "Grass", "Bụi", "Terrain", "Water", "Realistic", "Foliage", "Crown", "Tree", "tree", "Flag", "Lamp", "Smoke", "Waterfall", "Cave", "Valley", "Backdrop", "Football", "Givers", "Elder", "Police", "Story", "Npc", "NPC", "/Lod", "Vehicles/", "City_bus"]
const MAX_TRIS := 6000
# Looked at (CaptureLooseProps --kinds): house doorsteps (351), wall pieces (355),
# the low road wall's blocks (374/376/377), the footbridge's parapet stones
# (383-385), the gate's planters (661), cubes inside the houses (692) and the
# canal gangway: part of a building, not loose.
const EXCLUDE := ["mesh_351", "mesh_355", "mesh_374", "mesh_376", "mesh_377", "mesh_383", "mesh_384", "mesh_385", "mesh_661", "mesh_692", "Gangway_canal_planks", "Gangway_pond_bridge"]


func _run() -> void:
	var scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	await _frames(120)
	var lo := Vector2(-140.0, -175.0)
	var hi := Vector2(140.0, 75.0)
	var out: Array = []
	var meshes := 0
	for mi in scene.find_children("", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if m.mesh == null or not (m.mesh is ArrayMesh) or not m.is_visible_in_tree():
			continue
		var path := str(m.get_path())
		var skip := false
		for s: String in SKIP:
			if s in path:
				skip = true
				break
		if skip or str(m.name) in EXCLUDE:
			continue
		var mab: AABB = m.global_transform * m.get_aabb()
		if mab.end.x < lo.x or mab.position.x > hi.x or mab.end.z < lo.y or mab.position.z > hi.y or mab.size.length() > 600.0:
			continue
		meshes += 1
		var xf := m.global_transform
		var am: ArrayMesh = m.mesh
		for si in am.get_surface_count():
			if am.surface_get_primitive_type(si) != Mesh.PRIMITIVE_TRIANGLES:
				continue
			var arr := am.surface_get_arrays(si)
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var idx = arr[Mesh.ARRAY_INDEX]
			var n: int = idx.size() if idx != null else v.size()
			if n < 3 or n > 900000:
				continue
			var world := PackedVector3Array()
			world.resize(v.size())
			for i in v.size():
				world[i] = xf * v[i]
			# union-find over welded vertices
			var key_of := {}
			var parent := PackedInt32Array()
			var vid := PackedInt32Array()
			vid.resize(v.size())
			for i in v.size():
				var w := world[i]
				var k := Vector3i(roundi(w.x * 100.0), roundi(w.y * 100.0), roundi(w.z * 100.0))
				if not key_of.has(k):
					key_of[k] = parent.size()
					parent.append(parent.size())
				vid[i] = key_of[k]
			var find := func(a: int) -> int:
				while parent[a] != a:
					parent[a] = parent[parent[a]]
					a = parent[a]
				return a
			for t in range(0, n, 3):
				var a0: int = vid[idx[t] if idx != null else t]
				for k2 in [1, 2]:
					var b0: int = vid[idx[t + k2] if idx != null else t + k2]
					var ra: int = find.call(a0)
					var rb: int = find.call(b0)
					if ra != rb:
						parent[ra] = rb
			# pieces: AABB + triangles
			var pab := {}
			var ptri := {}
			for t in range(0, n, 3):
				var i0: int = idx[t] if idx != null else t
				var r: int = find.call(vid[i0])
				var tri_ab := AABB(world[i0], Vector3.ZERO).expand(world[idx[t + 1] if idx != null else t + 1]).expand(world[idx[t + 2] if idx != null else t + 2])
				if pab.has(r):
					pab[r] = (pab[r] as AABB).merge(tri_ab)
					(ptri[r] as Array).append(t / 3)
				else:
					pab[r] = tri_ab
					ptri[r] = [t / 3]
			# objects: pieces whose boxes touch (a chair's legs and seat), through a 1 m grid
			var keys: Array = pab.keys()
			var small: Array = []
			for r in keys:
				var ab: AABB = pab[r]
				# two tiers: loose (<=1.9 m, tumbles and can shatter) and
				# demolishable (<=3.4 m: market stalls, carts, troughs -- only a
				# heavy blow breaks them into chunks, otherwise they just topple)
				if maxf(ab.size.x, ab.size.z) <= 3.4 and ab.size.y <= 3.0:
					small.append(r)
			var gparent := {}
			for r in small:
				gparent[r] = r
			var gfind := func(a):
				while gparent[a] != a:
					gparent[a] = gparent[gparent[a]]
					a = gparent[a]
				return a
			var grid := {}
			for r in small:
				var ab: AABB = (pab[r] as AABB).grow(0.02)
				for gx in range(floori(ab.position.x), floori(ab.end.x) + 1):
					for gz in range(floori(ab.position.z), floori(ab.end.z) + 1):
						var gk := Vector2i(gx, gz)
						if grid.has(gk):
							for o in grid[gk]:
								if (pab[o] as AABB).grow(0.02).intersects(ab):
									var ra = gfind.call(r)
									var rb = gfind.call(o)
									if ra != rb:
										gparent[ra] = rb
							(grid[gk] as Array).append(r)
						else:
							grid[gk] = [r]
			var objs := {}
			for r in small:
				var g = gfind.call(r)
				if not objs.has(g):
					objs[g] = {"ab": pab[r], "tris": []}
				objs[g].ab = (objs[g].ab as AABB).merge(pab[r])
				(objs[g].tris as Array).append_array(ptri[r])
			for g in objs:
				var ob: Dictionary = objs[g]
				var ab: AABB = ob.ab
				var across := maxf(ab.size.x, ab.size.z)
				var thin := minf(ab.size.x, ab.size.z)
				if across < 0.18 or ab.size.y < 0.15:
					continue
				# two tiers: loose (tumbles, can shatter) up to ~1.8 m, and
				# demolishable (market stalls, carts, troughs) up to ~3.4 m that
				# only a heavy blow breaks into chunks. Long thin runs (fence
				# lines, low walls) are left alone: they are scenery, not props.
				var big := across > 1.8 or ab.size.y > 1.6
				if big:
					if across > 3.4 or ab.size.y > 3.0 or ab.size.y < 0.8:
						continue
					if thin < 0.3 or thin > 2.6:
						continue
					if ab.size.x * ab.size.z > 9.0:
						continue
				elif across > 1.8 or ab.size.y > 1.6 or thin < 0.15:
					continue
				if minf(ab.size.x, ab.size.z) < 0.15 and not big:
					continue # a plank on edge, a bench leg, a sign: not a thing that tumbles
				var tris: Array = ob.tris
				if tris.size() < 12 or tris.size() > MAX_TRIS or tris.size() * 3 >= n:
					continue # the whole surface is the object: left alone (it has its own node)
				var c := ab.get_center()
				var ground: float = scene._ground_height(c.x, c.z, ab.position.y + 0.3)
				if absf(ab.position.y - ground) > (0.35 if big else 0.25):
					continue # on a shelf, a roof, in the air
				out.append({"path": str(scene.get_path_to(m)), "s": si, "tris": tris, "c": [snappedf(c.x, 0.01), snappedf(c.y, 0.01), snappedf(c.z, 0.01)], "size": [snappedf(ab.size.x, 0.01), snappedf(ab.size.y, 0.01), snappedf(ab.size.z, 0.01)], "big": big})
	var f := FileAccess.open("res://assets/loose_props.json", FileAccess.WRITE)
	f.store_string(JSON.stringify({"version": 1, "note": "Loose objects cut out of the village's merged meshes (tools/BakeLooseProps.gd); game/world/LooseProps.gd makes them knockable.", "props": out}))
	f.close()
	print("LOOSE meshes %d, objects %d" % [meshes, out.size()])
	out.sort_custom(func(a, b): return a.c[2] < b.c[2])
	for o in out:
		print("LOOSE %-40s s%d at (%6.1f, %4.1f, %6.1f) size (%.2f, %.2f, %.2f) tris %d" % [str(o.path).get_file(), o.s, o.c[0], o.c[1], o.c[2], o.size[0], o.size[1], o.size[2], o.tris.size()])
	quit()
