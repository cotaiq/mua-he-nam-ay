extends RefCounted
# game/life/activities/paintball/PaintballMeshes.gd — procedural meshes of the
# paintball field: the marker (a real paintball gun: body, grip and trigger
# guard, barrel, the ball hopper on top, the CO2 bottle at the back), the mask
# and vest every player wears in a match, the field's bunkers and the flag.
# The marker's frame: the grip at the origin, +Z along the barrel, +Y up;
# "Muzzle" marks the barrel's end, "ForeGrip" where the left hand holds.

const TEAM := [Color(0.86, 0.16, 0.14), Color(0.13, 0.42, 0.9)] # đỏ, xanh


static func mat(c: Color, rough := 0.6, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	return m


static func _box(parent: Node3D, size: Vector3, pos: Vector3, m: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	mi.mesh = b
	mi.material_override = m
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi


static func _cyl(parent: Node3D, r: float, h: float, pos: Vector3, m: Material, rot := Vector3.ZERO, segs := 16) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = r
	c.bottom_radius = r
	c.height = h
	c.radial_segments = segs
	c.rings = 1
	mi.mesh = c
	mi.material_override = m
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi


static func marker(team := 0) -> Node3D:
	var root := Node3D.new()
	root.name = "Marker"
	var body := mat(Color(0.12, 0.12, 0.13), 0.45, 0.4)
	var accent := mat(TEAM[clampi(team, 0, 1)], 0.5)
	var steel := mat(Color(0.55, 0.57, 0.6), 0.3, 0.8)
	# the body over the grip, the barrel out front
	_box(root, Vector3(0.05, 0.07, 0.24), Vector3(0.0, 0.07, 0.05), body)
	_box(root, Vector3(0.035, 0.1, 0.045), Vector3(0.0, 0.0, 0.0), body, Vector3(deg_to_rad(-12.0), 0.0, 0.0)) # grip
	_box(root, Vector3(0.012, 0.04, 0.06), Vector3(0.0, 0.025, 0.045), steel) # trigger guard
	_cyl(root, 0.013, 0.3, Vector3(0.0, 0.085, 0.32), steel, Vector3(PI * 0.5, 0.0, 0.0))
	_box(root, Vector3(0.034, 0.05, 0.05), Vector3(0.0, 0.035, 0.17), body) # fore grip
	# the hopper on top, the team colour, balls seen through it
	var hop := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.07
	sm.height = 0.12
	hop.mesh = sm
	hop.material_override = accent
	hop.position = Vector3(0.0, 0.17, 0.06)
	hop.scale = Vector3(0.9, 1.0, 1.3)
	root.add_child(hop)
	_cyl(root, 0.018, 0.05, Vector3(0.0, 0.12, 0.06), body)
	# the CO2 bottle under the back
	_cyl(root, 0.026, 0.2, Vector3(0.0, 0.02, -0.12), steel, Vector3(PI * 0.5, 0.0, 0.0))
	var muzzle := Marker3D.new()
	muzzle.name = "Muzzle"
	muzzle.position = Vector3(0.0, 0.085, 0.48)
	root.add_child(muzzle)
	var fore := Marker3D.new()
	fore.name = "ForeGrip"
	fore.position = Vector3(0.0, 0.03, 0.17)
	root.add_child(fore)
	for mi in root.find_children("", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	return root


# Goggle mask: a padded band with a dark lens, sized for the children's heads.
static func mask(team := 0) -> Node3D:
	var root := Node3D.new()
	root.name = "PaintMask"
	_box(root, Vector3(0.2, 0.07, 0.04), Vector3(0.0, 0.0, 0.1), mat(Color(0.05, 0.06, 0.08), 0.15, 0.3)) # lens
	_box(root, Vector3(0.22, 0.09, 0.05), Vector3(0.0, -0.08, 0.09), mat(Color(0.15, 0.15, 0.16), 0.7)) # mouth guard
	_box(root, Vector3(0.23, 0.035, 0.2), Vector3(0.0, 0.0, 0.0), mat(TEAM[clampi(team, 0, 1)], 0.6)) # strap
	return root


# A padded vest in the team's colour (over the torso).
static func vest(team := 0) -> Node3D:
	var root := Node3D.new()
	root.name = "PaintVest"
	var m := mat(TEAM[clampi(team, 0, 1)], 0.8)
	_box(root, Vector3(0.3, 0.3, 0.2), Vector3.ZERO, m)
	_box(root, Vector3(0.31, 0.04, 0.21), Vector3(0.0, 0.08, 0.0), mat(Color(0.1, 0.1, 0.1), 0.6))
	return root


# A bunker of `kind` (thung | lop | tuong | uhoi | uhoi_to), with its collider.
# Returns [node, half extents on the ground (x, z), height].
static func bunker(kind: String) -> Array:
	var root := Node3D.new()
	root.name = "Bunker_" + kind
	var size := Vector3(1.0, 1.0, 1.0)
	match kind:
		"thung": # three oil drums side by side
			var cols := [Color(0.15, 0.35, 0.7), Color(0.75, 0.2, 0.15), Color(0.2, 0.55, 0.3)]
			for i in 3:
				_cyl(root, 0.29, 0.88, Vector3(-0.62 + i * 0.62, 0.44, 0.0), mat(cols[i], 0.5, 0.3))
			size = Vector3(1.85, 0.9, 0.6)
		"lop": # tyres stacked in a wall
			for i in 3:
				for j in 2:
					var t := MeshInstance3D.new()
					var tm := TorusMesh.new()
					tm.inner_radius = 0.18
					tm.outer_radius = 0.36
					t.mesh = tm
					t.material_override = mat(Color(0.08, 0.08, 0.08), 0.9)
					t.position = Vector3(-0.4 + j * 0.8, 0.1 + i * 0.2, 0.0)
					root.add_child(t)
			size = Vector3(1.6, 0.7, 0.72)
		"tuong": # a plank wall on two posts
			_box(root, Vector3(2.2, 1.3, 0.1), Vector3(0.0, 0.65, 0.0), mat(Color(0.5, 0.36, 0.22), 0.9))
			for x in [-1.0, 1.0]:
				_box(root, Vector3(0.1, 1.4, 0.16), Vector3(x, 0.7, 0.0), mat(Color(0.35, 0.25, 0.15), 0.9))
			size = Vector3(2.2, 1.3, 0.16)
		"uhoi": # an inflatable block
			var c := MeshInstance3D.new()
			var cm := CapsuleMesh.new()
			cm.radius = 0.45
			cm.height = 1.6
			c.mesh = cm
			c.material_override = mat(Color(0.98, 0.78, 0.12), 0.35)
			c.position = Vector3(0.0, 0.45, 0.0)
			c.rotation = Vector3(0.0, 0.0, PI * 0.5)
			root.add_child(c)
			size = Vector3(1.6, 0.9, 0.9)
		_: # "uhoi_to": a tall inflatable can
			_cyl(root, 0.55, 1.6, Vector3(0.0, 0.8, 0.0), mat(Color(0.95, 0.4, 0.1), 0.35), Vector3.ZERO, 20)
			size = Vector3(1.1, 1.6, 1.1)
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	cs.position = Vector3(0.0, size.y * 0.5, 0.0)
	body.add_child(cs)
	root.add_child(body)
	return [root, Vector2(size.x * 0.5, size.z * 0.5), size.y]


static func flag() -> Node3D:
	var root := Node3D.new()
	root.name = "PaintFlag"
	_cyl(root, 0.02, 1.6, Vector3(0.0, 0.8, 0.0), mat(Color(0.85, 0.85, 0.82), 0.4, 0.5))
	var cloth := _box(root, Vector3(0.6, 0.38, 0.01), Vector3(0.3, 1.38, 0.0), mat(Color(1.0, 0.82, 0.15), 0.8))
	cloth.name = "Cloth"
	return root


# A round splash of paint with ragged arms (white: the Decal's modulate colours it).
static func splat_texture() -> Texture2D:
	var n := 64
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var arms: Array = []
	for i in 9:
		arms.append([rng.randf() * TAU, rng.randf_range(0.55, 1.0), rng.randf_range(0.1, 0.25)])
	for y in n:
		for x in n:
			var p := Vector2(x - n * 0.5, y - n * 0.5) / (n * 0.5)
			var r := p.length()
			var a := 1.0 if r < 0.45 else 0.0
			var ang := atan2(p.y, p.x)
			for arm in arms:
				var d := absf(wrapf(ang - float(arm[0]), -PI, PI))
				if d < float(arm[2]) * (1.0 - r) * 2.0 and r < float(arm[1]):
					a = 1.0
			img.set_pixel(x, y, Color(1, 1, 1, a))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)
