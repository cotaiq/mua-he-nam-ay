extends RefCounted
# game/life/HouseBuilder.gd — "Nhà em" (spec A4 amendment, 3b Task 0; rebuilt
# 2026-10-25 as a two-storey country villa): ochre walls with white mouldings,
# green louvred shutters, a columned verandah under a balcony with a vase
# balustrade, a tiled hip roof over both floors, a masonry stair up the right
# side to the upper rooms, Meshy furniture (assets/meshy/home, MeshyFit) in
# both floors, the brick yard, bamboo fence + gate, well, clothes line,
# haystack, a cleared 6 x 6 m vegetable plot (3c) and all the collision.
#
# Everything is authored in a LOCAL frame — x across the house (3 bays, -x is
# the left bay seen from the yard), +z towards the road, y up — and the root
# node is rotated so local +z faces the road (world -x). Geometry is built
# with SurfaceTool (clockwise front faces, flat normals from
# generate_normals()) and merged into one MeshInstance3D per material; all
# surfaces use Realism's triplanar recipes (`realism._surface`), so no UVs.
#
# The lot was picked OFFLINE (deterministic; see task-0-report.md): every
# 18 x 16 / 17 x 15 rectangle within 45 m of the spawn (0, 0, 16) was tested
# against scene_data.collision (no collider of any kind inside, no water /
# canal spot within 3 m) and assets/textures/grass_mask.png (lawn = free
# land, the roads are not lawn). West of the road every other candidate hits
# houses or trees and east of it is rice field / canal, so the only clear lot
# is this lawn at x -44.5..-30, z -2..14.7, behind the NÔNG SẢN QUÊ shop,
# facing the west village road (x ~ -46). The terrain collider there is flat
# (-0.05 m everywhere, `_ground_height` 0.0). VerifyGame re-checks all of it.

const R := preload("res://Realism.gd")
const MeshyFit = preload("res://game/world/MeshyFit.gd")

const LOT_CENTRE := Vector3(-37.25, 0.0, 6.3)
const LOT_HALF := Vector2(8.4, 7.2) # local half-width (x) and half-depth (z)

const FLOOR_Y := 0.35 # raised plinth (nền nhà)
# House body, outer wall faces (local).
const HX0 := -7.8
const HX1 := 1.8
const HZB := -6.6
const HZF := -0.6
const WT := 0.22 # wall thickness
const WALL_TOP := 3.25 # the ground floor's ceiling: the underside of the upper floor's slab
const UPPER_Y := 3.45 # the upper floor (tầng 2)
const UPPER_TOP := 6.25 # the upper rooms' ceiling; the roof's eaves sit at this height
const PLINTH := [-8.15, -6.95, 2.15, 1.3] # x0, z0, x1, z1
const DOOR_X := -3.0
const DOOR_HALF := 0.8 # opening -3.8..-2.2
const WIN_X := [-6.2, 0.2]
const WIN_HALF := 0.6
const SILL_Y := 1.15
const WIN_TOP := 2.1
# Hip roof over both floors: every eave at EAVE_Y, the front slope reaching out
# over the balcony (its columns carry the eave beam).
const EAVE_Y := UPPER_TOP
const RIDGE_Y := 8.35
const EAVE := [-8.5, -7.15, 2.5, 1.65] # x0, z0, x1, z1
const RIDGE_Z := -2.75
const RIDGE_X := [-6.2, 0.2]
const ROOF_T := 0.14
const COLUMN_Z := 0.95
const COLUMN_X := [-7.4, -4.6, -1.4, 1.4] # in from the corners: the balcony's side balustrades pass outside them
const BALCONY_Z := 1.3 # the balcony's front edge, over the verandah
# The outside stair (cầu thang ngoài) up the right side: foot by the yard,
# head at a landing in front of the upper floor's side door.
const STAIR_X := [2.2, 3.45]
const STAIR_Z := [0.75, -4.35] # foot, head
const LANDING_X := [HX1, 3.45]
const LANDING_Z := [-6.6, -4.35]
const STAIR_STEPS := 18
const SIDE_DOOR_Z := -5.5
const SIDE_DOOR_HALF := 0.6
const FENCE_X := 8.35
const FENCE_ZF := 7.05
const FENCE_ZB := -7.1
const GATE_HALF := 0.95
const VEG_PLOT := [2.3, 0.8, 8.25, 6.8] # x0, z0, x1, z1: cleared for 3c's beds

# Interaction / NPC points (local; y is the floor they stand on).
const GATE := Vector3(-3.0, 0.0, 6.4)
const BED := Vector3(-5.1, FLOOR_Y, -5.2)
const CHEST := Vector3(0.7, FLOOR_Y, -5.1)
const MOTHER := Vector3(-1.5, 0.03, 2.9)
const LAMP := Vector3(-3.0, 2.6, -3.3)
const LAMP_UP := Vector3(-3.0, UPPER_Y + 2.2, -3.3)
const LABEL := Vector3(-3.0, 2.95, FENCE_ZF)
# Up the outside stair to the upper floor's side door and on to the balcony.
const ROUTE_UP := [Vector3(2.8, 0.0, 1.6), Vector3(2.8, 0.0, 0.4), Vector3(2.8, UPPER_Y, -4.6), Vector3(2.6, UPPER_Y, -5.5), Vector3(0.9, UPPER_Y, -5.5), Vector3(-1.2, UPPER_Y, -2.6), Vector3(-3.0, UPPER_Y, -2.2), Vector3(-3.0, UPPER_Y, 0.5)]
# Walkable waypoints from the gate, up the steps, through the door.
const ROUTE_IN := [Vector3(-3.0, 0.0, 2.9), Vector3(-3.0, 0.0, 0.5), Vector3(-3.0, 0.0, -2.0)]
const ROUTE_BED := [Vector3(-4.9, 0.0, -2.3), Vector3(-5.1, 0.0, -5.2)]
const ROUTE_CHEST := [Vector3(-0.6, 0.0, -2.4), Vector3(-0.15, 0.0, -4.8), Vector3(0.7, 0.0, -5.1)] # round the kitchen counter

var game = null
var root: Node3D = null
var body: StaticBody3D = null
var lamp: OmniLight3D = null
var lamp_up: OmniLight3D = null
# Daylight bounce through the door and windows. SDFGI alone leaves the sealed
# room black; this shadowed fill (it can't leak through the walls) stands in
# for the light a real room gets off the bright yard. Home fades it by night.
var fill: OmniLight3D = null
var fill_up: OmniLight3D = null
const FILL_DAY := 1.3
const FILL_NIGHT := 0.08
# Local collision boxes {"c": centre, "s": size, "b": Basis, "floor": bool},
# kept so tests can walk the layout without physics.
var colliders: Array = []
# The furniture's footprints {"name", "c", "s"} (local, axis-aligned bounds of
# each placed piece), for the same layout tests.
var furniture: Array = []
var _st := {}
var _mats := {}


# --- Frame helpers (static, so tests and Home can use them without a build) ---

# Đống rơm: its centre in the lot frame, and in the world (SoftLanding lands crooks by it).
const HAY_LOCAL := Vector3(5.8, 0.0, -4.6)


static func haystack_centre() -> Vector3:
	return to_world(HAY_LOCAL)


static func to_world(p: Vector3) -> Vector3:
	# Root yaw -90 deg: local +x -> world +z, local +z -> world -x.
	return LOT_CENTRE + Vector3(-p.z, p.y, p.x)


static func to_local(w: Vector3) -> Vector3:
	var d := w - LOT_CENTRE
	return Vector3(d.z, d.y, -d.x)


# World XZ rectangle (x -> Rect2.x, z -> Rect2.y) of a local x/z box.
static func world_rect(x0: float, z0: float, x1: float, z1: float) -> Rect2:
	return Rect2(LOT_CENTRE.x - z1, LOT_CENTRE.z + x0, z1 - z0, x1 - x0)


static func lot_rect() -> Rect2:
	return world_rect(-LOT_HALF.x, -LOT_HALF.y, LOT_HALF.x, LOT_HALF.y)


# Which floor of the house a world point is on: {floor, ceiling} (local y), or
# {} when it is not inside the walls (the camera keeps between the two).
static func indoor_level(w: Vector3) -> Dictionary:
	if not interior_rect().has_point(Vector2(w.x, w.z)):
		return {}
	if w.y > UPPER_Y - 0.6:
		return {"floor": UPPER_Y, "ceiling": UPPER_TOP}
	return {"floor": FLOOR_Y, "ceiling": WALL_TOP}


static func stair_rect() -> Rect2:
	return world_rect(LANDING_X[0], LANDING_Z[0], STAIR_X[1] + 0.1, STAIR_Z[0] + 0.1)


static func plinth_rect() -> Rect2:
	return world_rect(PLINTH[0], PLINTH[1], PLINTH[2], PLINTH[3])


static func interior_rect() -> Rect2:
	return world_rect(HX0 + WT, HZB + WT, HX1 - WT, HZF - WT)


static func veg_plot_rect() -> Rect2:
	return world_rect(VEG_PLOT[0], VEG_PLOT[1], VEG_PLOT[2], VEG_PLOT[3])


# Rects where RealismGrass must not grow (floors, yard, plot, well, haystack).
static func grass_free_rects() -> Array:
	return [
		world_rect(PLINTH[0] - 0.1, PLINTH[1] - 0.1, PLINTH[2] + 0.1, 2.3),
		world_rect(PLINTH[0] - 0.1, 1.2, PLINTH[2] + 0.2, FENCE_ZF + 0.9),
		world_rect(VEG_PLOT[0] - 0.1, VEG_PLOT[1] - 0.1, VEG_PLOT[2] + 0.1, VEG_PLOT[3] + 0.1),
		world_rect(4.6, -5.8, 7.0, -3.4),
		world_rect(LANDING_X[0], LANDING_Z[0] - 0.1, STAIR_X[1] + 0.2, STAIR_Z[0] + 0.2),
	]


# World waypoints from the gate to "bed" or "chest" (VerifyGame walks them).
static func route(to: String) -> Array:
	var pts: Array = []
	for p in (ROUTE_UP if to == "up" else ROUTE_IN + (ROUTE_BED if to == "bed" else ROUTE_CHEST)):
		pts.append(to_world(p))
	return pts


# --- Build ---

func build(g) -> Node3D:
	game = g
	root = Node3D.new()
	root.name = "Home_House"
	root.position = LOT_CENTRE
	root.rotation.y = -PI * 0.5
	body = StaticBody3D.new()
	body.name = "HouseCollision"
	root.add_child(body)
	_plinth_and_steps()
	_walls()
	_door_and_windows()
	_ceiling_and_frame()
	_verandah()
	_balcony()
	_mouldings()
	_roof()
	_side_stair()
	_altar()
	_chest_and_kitchen()
	_furnish()
	_hanging_lamp()
	_yard_and_plot()
	_fence_and_gate()
	_well()
	_clothes_line()
	_haystack()
	_commit()
	if game != null and "scene_root" in game and game.scene_root != null:
		game.scene_root.add_child(root)
		_register_lamp()
	return root


func _commit() -> void:
	for key in _st:
		var st: SurfaceTool = _st[key]
		st.generate_normals()
		var mi := MeshInstance3D.new()
		mi.name = "House_" + str(key)
		mi.mesh = st.commit()
		mi.material_override = _mat(key)
		root.add_child(mi)
	_st.clear()


# --- Materials: Realism's triplanar recipes, flat colours as a fallback ---

func _recipe(key: String) -> Dictionary:
	match key:
		"plaster": return {"base": Color(0.9, 0.87, 0.78), "top": R.PLASTER, "side": R.PLASTER, "tint": 0.9, "grime": 0.8, "normal": 0.9, "tile": 1.8}
		"villa": return {"base": Color(0.95, 0.8, 0.5), "top": R.PLASTER, "side": R.PLASTER, "tint": 0.92, "grime": 0.6, "normal": 0.8, "tile": 1.8}
		"trim": return {"base": Color(0.96, 0.95, 0.9), "top": R.PLASTER, "side": R.PLASTER, "tint": 0.95, "grime": 0.45, "normal": 0.5, "tile": 1.6}
		"shutter": return {"base": Color(0.2, 0.42, 0.3), "top": R.PAINT, "side": R.PAINT, "tint": 1.0, "rough": 0.55}
		"floor_wood": return {"base": Color(0.5, 0.33, 0.2), "top": R.WOOD, "side": R.WOOD, "tint": 0.9, "rough": 0.6, "tile": 1.2}
		"floor_tile": return {"base": Color(0.78, 0.72, 0.62), "top": R.CONCRETE, "side": R.CONCRETE, "tint": 0.85, "rough": 0.45, "tile": 0.8}
		"plinth": return {"base": Color(0.62, 0.34, 0.24), "top": R.BRICK, "side": R.ROCK, "tint_top": 0.5, "tint_side": 0.35, "tile": 3.6, "grime": 0.3}
		"yard": return {"base": Color(0.63, 0.35, 0.25), "top": R.BRICK, "side": R.BRICK, "tint": 0.45, "tile": 2.0, "macro": 0.25}
		"roof": return {"base": Color(0.5, 0.22, 0.14), "top": R.ROOF, "side": R.ROOF, "tint_top": 0.55, "tint_side": 0.55, "slope": true, "top_start": 0.3, "top_end": 0.5, "normal": 1.15, "macro": 0.22}
		"ridge": return {"base": Color(0.42, 0.2, 0.13), "top": R.ROOF, "side": R.BRICK, "tint": 0.6, "slope": true, "top_start": 0.3, "top_end": 0.5}
		"roof_under": return {"base": Color(0.36, 0.24, 0.15), "top": R.WOOD, "side": R.WOOD, "tint": 0.9}
		"wood": return {"base": Color(0.44, 0.29, 0.17), "top": R.WOOD, "side": R.WOOD, "tint": 0.9, "rough": 0.85}
		"wood_dark": return {"base": Color(0.27, 0.16, 0.09), "top": R.WOOD, "side": R.WOOD, "tint": 0.92, "rough": 0.8}
		"lacquer": return {"base": Color(0.36, 0.11, 0.07), "top": R.WOOD, "side": R.WOOD, "tint": 0.95, "rough": 0.45}
		"ceiling": return {"base": Color(0.74, 0.63, 0.44), "top": R.FABRIC, "side": R.FABRIC, "tint": 0.9}
		"bamboo": return {"base": Color(0.64, 0.58, 0.36), "top": R.WOOD, "side": R.WOOD, "tint": 0.9, "rough": 0.7}
		"mat": return {"base": Color(0.8, 0.7, 0.45), "top": R.FABRIC, "side": R.FABRIC, "tint": 0.9}
		"cloth_white": return {"base": Color(0.88, 0.88, 0.84), "top": R.FABRIC, "side": R.FABRIC, "tint": 0.95}
		"cloth_blue": return {"base": Color(0.3, 0.42, 0.55), "top": R.FABRIC, "side": R.FABRIC, "tint": 0.95}
		"cloth_brown": return {"base": Color(0.3, 0.22, 0.16), "top": R.FABRIC, "side": R.FABRIC, "tint": 0.95}
		"cloth_rose": return {"base": Color(0.66, 0.38, 0.35), "top": R.FABRIC, "side": R.FABRIC, "tint": 0.95}
		"stone": return {"base": Color(0.56, 0.53, 0.48), "top": R.ROCK, "side": R.ROCK, "tint": 0.5, "tile": 1.4}
		"clay": return {"base": Color(0.6, 0.34, 0.2), "top": R.MUD, "side": R.MUD, "tint": 0.8, "tile": 0.8}
		"glazed": return {"base": Color(0.22, 0.16, 0.12), "top": R.PAINT, "side": R.PAINT, "tint": 1.0, "rough": 0.35, "spec": 0.6}
		"porcelain": return {"base": Color(0.88, 0.88, 0.86), "top": R.PAINT, "side": R.PAINT, "tint": 1.0, "rough": 0.3, "spec": 0.6}
		"metal": return {"base": Color(0.35, 0.35, 0.34), "top": R.METAL, "side": R.METAL, "tint": 1.0, "metal": 0.6, "rough": 0.5}
		"brass": return {"base": Color(0.72, 0.56, 0.26), "top": R.METAL, "side": R.METAL, "tint": 1.0, "metal": 0.8, "rough": 0.35}
		"red": return {"base": Color(0.6, 0.1, 0.08), "top": R.PAINT, "side": R.PAINT, "tint": 1.0}
		"gold": return {"base": Color(0.8, 0.62, 0.25), "top": R.PAINT, "side": R.PAINT, "tint": 1.0, "metal": 0.5, "rough": 0.4}
		"photo": return {"base": Color(0.52, 0.47, 0.4), "top": R.PAINT, "side": R.PAINT, "tint": 1.0}
		"straw": return {"base": Color(0.78, 0.66, 0.36), "top": R.HEDGE, "side": R.HEDGE, "tint": 0.9}
		"soil": return {"base": Color(0.36, 0.26, 0.18), "top": R.MUD, "side": R.MUD, "tint": 0.7}
		"shade": return {"base": Color(0.22, 0.4, 0.36), "top": R.PAINT, "side": R.PAINT, "tint": 1.0, "rough": 0.4}
		"bulb": return {"base": Color(1.0, 0.93, 0.78), "top": R.PAINT, "side": R.PAINT, "tint": 1.0, "emission": Color(1.0, 0.8, 0.5), "emission_energy": 0.6}
		"fruit": return {"base": Color(0.9, 0.55, 0.15), "top": R.PAINT, "side": R.PAINT, "tint": 1.0, "rough": 0.5}
		"leaf": return {"base": Color(0.36, 0.55, 0.22), "top": R.PAINT, "side": R.PAINT, "tint": 1.0}
		"rope": return {"base": Color(0.55, 0.45, 0.3), "top": R.FABRIC, "side": R.FABRIC, "tint": 0.9}
	return {"base": Color(0.6, 0.6, 0.6)}


func _mat(key: String) -> Material:
	if _mats.has(key):
		return _mats[key]
	var m: Material
	if key == "water":
		var w := StandardMaterial3D.new()
		w.albedo_color = Color(0.05, 0.09, 0.09)
		w.roughness = 0.06
		m = w
	else:
		var p := _recipe(key)
		var rl = game.realism if game != null and "realism" in game else null
		if rl != null and rl.albedo_layers != null:
			m = rl._surface(p)
		else:
			var sm := StandardMaterial3D.new()
			sm.albedo_color = p.get("base", Color(0.6, 0.6, 0.6))
			m = sm
	_mats[key] = m
	return m


# --- Geometry primitives (local frame; clockwise = front) ---

func _st_for(key: String) -> SurfaceTool:
	if not _st.has(key):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		_st[key] = st
	return _st[key]


func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, outward: Vector3) -> void:
	# Godot's Plane(a, b, c) normal (the one generate_normals uses) is
	# (a - c) x (a - b); swap to make it point outward (clockwise front).
	if (a - c).cross(a - b).dot(outward) < 0.0:
		var t := b
		b = c
		c = t
	st.add_vertex(a)
	st.add_vertex(b)
	st.add_vertex(c)


func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, outward: Vector3) -> void:
	_tri(st, a, b, c, outward)
	_tri(st, a, c, d, outward)


func _box(key: String, c: Vector3, s: Vector3, b := Basis()) -> void:
	var st := _st_for(key)
	st.set_smooth_group(-1)
	var ax := b.x * (s.x * 0.5)
	var ay := b.y * (s.y * 0.5)
	var az := b.z * (s.z * 0.5)
	for f in [[ax, ay, az], [-ax, ay, az], [ay, az, ax], [-ay, az, ax], [az, ax, ay], [-az, ax, ay]]:
		var n: Vector3 = f[0]
		var u: Vector3 = f[1]
		var v: Vector3 = f[2]
		_quad(st, c + n - u - v, c + n + u - v, c + n + u + v, c + n - u + v, n)


# Axis-aligned box from min/max corners.
func _aabb(key: String, lo: Vector3, hi: Vector3, collide := false) -> void:
	_box(key, (lo + hi) * 0.5, hi - lo)
	if collide:
		_col((lo + hi) * 0.5, hi - lo)


# Cylinder (or frustum/cone with r_top) along basis y from `base`.
func _cyl(key: String, base: Vector3, r: float, h: float, seg := 10, b := Basis(), r_top := -1.0, caps := true, inward := false) -> void:
	var st := _st_for(key)
	var flip := -1.0 if inward else 1.0
	var rt := r if r_top < 0.0 else r_top
	var top := base + b.y * h
	for i in seg:
		var a0 := TAU * float(i) / float(seg)
		var a1 := TAU * float(i + 1) / float(seg)
		var d0 := b * Vector3(cos(a0), 0.0, sin(a0))
		var d1 := b * Vector3(cos(a1), 0.0, sin(a1))
		st.set_smooth_group(1)
		_quad(st, base + d0 * r, base + d1 * r, top + d1 * rt, top + d0 * rt, (d0 + d1) * flip)
		if caps:
			st.set_smooth_group(-1)
			_tri(st, top, top + d0 * rt, top + d1 * rt, b.y)
			_tri(st, base, base + d0 * r, base + d1 * r, -b.y)


# Hollow ring (well shaft): outer + inner walls and the top rim.
func _ring(key: String, base: Vector3, r_out: float, r_in: float, h: float, seg := 16) -> void:
	var st := _st_for(key)
	var up := Vector3(0.0, h, 0.0)
	for i in seg:
		var a0 := TAU * float(i) / float(seg)
		var a1 := TAU * float(i + 1) / float(seg)
		var d0 := Vector3(cos(a0), 0.0, sin(a0))
		var d1 := Vector3(cos(a1), 0.0, sin(a1))
		st.set_smooth_group(1)
		_quad(st, base + d0 * r_out, base + d1 * r_out, base + up + d1 * r_out, base + up + d0 * r_out, d0 + d1)
		st.set_smooth_group(2)
		_quad(st, base + d0 * r_in, base + d1 * r_in, base + up + d1 * r_in, base + up + d0 * r_in, -(d0 + d1))
		st.set_smooth_group(-1)
		_quad(st, base + up + d0 * r_in, base + up + d1 * r_in, base + up + d1 * r_out, base + up + d0 * r_out, Vector3.UP)


# A cylinder lying from a to b (rails, rope, beams).
func _rod(key: String, a: Vector3, b: Vector3, r: float, seg := 6) -> void:
	var d := b - a
	var y := d.normalized()
	var x := y.cross(Vector3.UP if absf(y.y) < 0.95 else Vector3.RIGHT).normalized()
	var z := x.cross(y).normalized()
	_cyl(key, a, r, d.length(), seg, Basis(x, y, z))


# A convex outline (Vector2 in the plane across `axis`) extruded from a to b
# along local x (axis 0) or z (axis 2). Outline u/v are (z, y) or (x, y).
func _prism(key: String, outline: Array, a: float, b: float, axis: int) -> void:
	var st := _st_for(key)
	st.set_smooth_group(-1)
	var to3 := func(p: Vector2, w: float) -> Vector3:
		return Vector3(w, p.y, p.x) if axis == 0 else Vector3(p.x, p.y, w)
	var centre := Vector2.ZERO
	for p in outline:
		centre += p
	centre /= float(outline.size())
	var n_a: Vector3 = Vector3(-1, 0, 0) if axis == 0 else Vector3(0, 0, -1)
	for i in range(1, outline.size() - 1):
		_tri(st, to3.call(outline[0], a), to3.call(outline[i], a), to3.call(outline[i + 1], a), n_a)
		_tri(st, to3.call(outline[0], b), to3.call(outline[i], b), to3.call(outline[i + 1], b), -n_a)
	for i in outline.size():
		var p: Vector2 = outline[i]
		var q: Vector2 = outline[(i + 1) % outline.size()]
		var mid := (p + q) * 0.5 - centre
		var e := q - p
		var n2 := Vector2(e.y, -e.x)
		if n2.dot(mid) < 0.0:
			n2 = -n2
		var out: Vector3 = to3.call(n2, 0.0) - to3.call(Vector2.ZERO, 0.0)
		_quad(st, to3.call(p, a), to3.call(q, a), to3.call(q, b), to3.call(p, b), out)


func _col(c: Vector3, s: Vector3, b := Basis(), is_floor := false) -> void:
	colliders.append({"c": c, "s": s, "b": b, "floor": is_floor})
	if body == null:
		return
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = s
	cs.shape = bs
	cs.transform = Transform3D(b, c)
	body.add_child(cs)


static func _hash(a: float, b: float) -> float:
	var n := sin(a * 12.9898 + b * 78.233) * 43758.5453
	return n - floorf(n)


# --- House body ---

func _plinth_and_steps() -> void:
	var x0: float = PLINTH[0]
	var z0: float = PLINTH[1]
	var x1: float = PLINTH[2]
	var z1: float = PLINTH[3]
	# Sunk 8 cm so it never floats over the terrain (-0.05 here).
	_box("plinth", Vector3((x0 + x1) * 0.5, (FLOOR_Y - 0.08) * 0.5, (z0 + z1) * 0.5), Vector3(x1 - x0, FLOOR_Y + 0.08, z1 - z0))
	_col(Vector3((x0 + x1) * 0.5, FLOOR_Y * 0.5 - 0.05, (z0 + z1) * 0.5), Vector3(x1 - x0, FLOOR_Y + 0.1, z1 - z0), Basis(), true)
	# Three brick steps (bậc tam cấp) up to the door, over a hidden ramp
	# collider (a CharacterBody3D can't climb a 0.35 m ledge by itself).
	var sx0 := DOOR_X - 0.95
	var sx1 := DOOR_X + 0.95
	_aabb("plinth", Vector3(sx0, -0.08, z1), Vector3(sx1, 0.233, z1 + 0.35))
	_aabb("plinth", Vector3(sx0, -0.08, z1 + 0.35), Vector3(sx1, 0.117, z1 + 0.7))
	var a := Vector3(0.0, -0.05, z1 + 0.8)
	var b := Vector3(0.0, FLOOR_Y, z1)
	var along := b - a
	var n := Vector3(0.0, -along.z, along.y).normalized()
	if n.y < 0.0:
		n = -n
	var basis := Basis(Vector3.RIGHT, n, Vector3.RIGHT.cross(n))
	_col(Vector3(DOOR_X, 0.0, 0.0) + (a + b) * 0.5 - n * 0.1, Vector3(sx1 - sx0, 0.2, along.length()), basis, true)


# A wall along x (axis 0: thickness t0..t1 in z) or along z (axis 2: thickness
# in x) from a0 to a1, y0..y1, with openings [centre, half width, bottom, top]:
# piers between them, fillers under and over each, the colliders of what is
# solid. A window (bottom above the floor) keeps a full-height collider: its
# slats and shutters are not a way in.
func _wall(axis: int, a0: float, a1: float, t0: float, t1: float, y0: float, y1: float, openings: Array, key := "villa") -> void:
	var box := func(u0: float, u1: float, v0: float, v1: float, collide: bool) -> void:
		var lo := Vector3(u0, v0, t0) if axis == 0 else Vector3(t0, v0, u0)
		var hi := Vector3(u1, v1, t1) if axis == 0 else Vector3(t1, v1, u1)
		_aabb(key, lo, hi, collide)
	var ops := openings.duplicate()
	ops.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
	var u := a0
	for o: Array in ops:
		var c := float(o[0])
		var hw := float(o[1])
		var ob := float(o[2])
		var ot := float(o[3])
		box.call(u, c - hw, y0, y1, true)
		if ob > y0 + 0.05:
			box.call(c - hw, c + hw, y0, ob, false)
			# the window: solid to the camera-free player all the way up
			var lo := Vector3(c - hw, y0, t0) if axis == 0 else Vector3(t0, y0, c - hw)
			var hi := Vector3(c + hw, y1, t1) if axis == 0 else Vector3(t1, y1, c + hw)
			_col((lo + hi) * 0.5, hi - lo)
		box.call(c - hw, c + hw, ot, y1, ob <= y0 + 0.05)
		u = c + hw
	box.call(u, a1, y0, y1, true)


func _walls() -> void:
	var g0 := FLOOR_Y - 0.01
	var dw := [DOOR_X, DOOR_HALF, g0, 2.55]
	var win := func(c: float, base: float) -> Array:
		return [c, WIN_HALF, base + SILL_Y - FLOOR_Y, base + 2.45 - FLOOR_Y]
	# ground floor: back, left (a window), right, front (door + two windows)
	_wall(0, HX0, HX1, HZB, HZB + WT, g0, WALL_TOP + 0.2, [win.call(0.2, FLOOR_Y)])
	_wall(2, HZB + WT, HZF - WT, HX0, HX0 + WT, g0, WALL_TOP + 0.2, [win.call(-3.7, FLOOR_Y)])
	_wall(2, HZB + WT, HZF - WT, HX1 - WT, HX1, g0, WALL_TOP + 0.2, [])
	_wall(0, HX0, HX1, HZF - WT, HZF, g0, WALL_TOP + 0.2, [win.call(WIN_X[0], FLOOR_Y), dw, win.call(WIN_X[1], FLOOR_Y)])
	# upper floor: the same walls, a back window, the side door off the landing,
	# the balcony door in the front between its two windows
	var u0 := UPPER_Y - 0.01
	_wall(0, HX0, HX1, HZB, HZB + WT, u0, UPPER_TOP, [win.call(-6.2, UPPER_Y), win.call(0.2, UPPER_Y)])
	_wall(2, HZB + WT, HZF - WT, HX0, HX0 + WT, u0, UPPER_TOP, [win.call(-3.7, UPPER_Y)])
	_wall(2, HZB + WT, HZF - WT, HX1 - WT, HX1, u0, UPPER_TOP, [[SIDE_DOOR_Z, SIDE_DOOR_HALF, u0, UPPER_Y + 2.15], win.call(-1.6, UPPER_Y)])
	_wall(0, HX0, HX1, HZF - WT, HZF, u0, UPPER_TOP, [win.call(WIN_X[0], UPPER_Y), [DOOR_X, DOOR_HALF, u0, UPPER_Y + 2.3], win.call(WIN_X[1], UPPER_Y)])


# A window: white surround, frame, vertical wooden slats (song cửa) and green
# louvred shutters folded back against the wall. `n` is the outward normal
# (local), `c` the opening's centre on the wall's outer face, sill/top in y.
func _window(c: Vector3, n: Vector3, half: float, sill: float, top: float) -> void:
	var t := Vector3(n.z, 0.0, -n.x) # along the wall (t, up, n right-handed)
	var at := func(u: float, y: float, d: float) -> Vector3:
		return Vector3(c.x, 0.0, c.z) + t * u + n * d + Vector3(0.0, y, 0.0)
	var rot := Basis(t, Vector3.UP, n)
	var piece := func(key: String, u: float, y: float, d: float, size: Vector3) -> void:
		_box(key, at.call(u, y, d), size, rot)
	# surround (chỉ cửa) and sill
	piece.call("trim", -half - 0.07, (sill + top) * 0.5, 0.02, Vector3(0.14, top - sill + 0.14, 0.05))
	piece.call("trim", half + 0.07, (sill + top) * 0.5, 0.02, Vector3(0.14, top - sill + 0.14, 0.05))
	piece.call("trim", 0.0, top + 0.1, 0.03, Vector3(half * 2.0 + 0.4, 0.2, 0.07))
	piece.call("trim", 0.0, sill - 0.04, 0.05, Vector3(half * 2.0 + 0.3, 0.08, 0.12))
	# frame and slats in the wall's middle
	piece.call("wood_dark", -half + 0.03, (sill + top) * 0.5, -WT * 0.5, Vector3(0.06, top - sill, WT))
	piece.call("wood_dark", half - 0.03, (sill + top) * 0.5, -WT * 0.5, Vector3(0.06, top - sill, WT))
	piece.call("wood_dark", 0.0, top - 0.03, -WT * 0.5, Vector3(half * 2.0, 0.06, WT))
	for k in range(1, 7):
		var su := -half + 0.06 + (half * 2.0 - 0.12) * float(k) / 7.0
		piece.call("wood", su, (sill + top) * 0.5, -WT * 0.5, Vector3(0.04, top - sill, 0.04))
	# the shutters, open flat to the wall, louvres as raised bars
	for side in [-1.0, 1.0]:
		var su: float = side * (half + 0.15 + half * 0.5)
		piece.call("shutter", su, (sill + top) * 0.5, 0.045, Vector3(half, top - sill - 0.04, 0.035))
		var bars := int((top - sill) / 0.09)
		for k in bars:
			var yy := sill + 0.08 + (top - sill - 0.16) * float(k) / float(maxi(1, bars - 1))
			piece.call("shutter", su, yy, 0.068, Vector3(half - 0.08, 0.025, 0.012))


# A doorway's frame and two leaves swung open into the room (n = outward normal).
func _door(c: Vector3, n: Vector3, half: float, y0: float, top: float, leaves := 2, hinge := -1.0) -> void:
	var t := Vector3(n.z, 0.0, -n.x)
	var rot := Basis(t, Vector3.UP, n)
	var at := func(u: float, y: float, d: float) -> Vector3:
		return Vector3(c.x, 0.0, c.z) + t * u + n * d + Vector3(0.0, y, 0.0)
	_box("wood_dark", at.call(-half + 0.05, (y0 + top) * 0.5, -WT * 0.5), Vector3(0.1, top - y0, WT + 0.02), rot)
	_box("wood_dark", at.call(half - 0.05, (y0 + top) * 0.5, -WT * 0.5), Vector3(0.1, top - y0, WT + 0.02), rot)
	_box("wood_dark", at.call(0.0, top - 0.05, -WT * 0.5), Vector3(half * 2.0, 0.1, WT + 0.02), rot)
	_box("trim", at.call(0.0, top + 0.12, 0.03), Vector3(half * 2.0 + 0.36, 0.22, 0.07), rot)
	var leaf_w := (half * 2.0 - 0.2) / float(leaves)
	for i in leaves:
		var side := (-1.0 if i == 0 else 1.0) if leaves > 1 else hinge
		var hinge_u: float = side * (half - 0.1)
		# swung 90 degrees inward: the leaf lies along -n from the hinge
		var lc: Vector3 = at.call(hinge_u - side * 0.03, (y0 + top - 0.1) * 0.5 + 0.02, -WT - leaf_w * 0.5)
		var lrot := Basis(n, Vector3.UP, -t)
		_box("wood", lc, Vector3(leaf_w, top - y0 - 0.14, 0.05), lrot)
		for by in [0.55, 1.3, 1.95]:
			_box("wood_dark", lc + Vector3(0.0, by - (top - y0) * 0.5, 0.0) + t * (-side * 0.03), Vector3(leaf_w - 0.08, 0.08, 0.065), lrot)
		_col(lc, (lrot * Vector3(leaf_w, top - y0 - 0.14, 0.05)).abs())


func _door_and_windows() -> void:
	var front := Vector3(0.0, 0.0, 1.0)
	_door(Vector3(DOOR_X, 0.0, HZF), front, DOOR_HALF, FLOOR_Y, 2.55)
	_door(Vector3(DOOR_X, 0.0, HZF), front, DOOR_HALF, UPPER_Y, UPPER_Y + 2.3)
	# its one leaf hinged at the back, folded into the corner off the walk
	_door(Vector3(HX1, 0.0, SIDE_DOOR_Z), Vector3(1.0, 0.0, 0.0), SIDE_DOOR_HALF, UPPER_Y, UPPER_Y + 2.15, 1, 1.0)
	for wx in WIN_X:
		_window(Vector3(wx, 0.0, HZF), front, WIN_HALF, SILL_Y, 2.45)
		_window(Vector3(wx, 0.0, HZF), front, WIN_HALF, UPPER_Y + SILL_Y - FLOOR_Y, UPPER_Y + 2.45 - FLOOR_Y)
	var back := Vector3(0.0, 0.0, -1.0)
	_window(Vector3(0.2, 0.0, HZB), back, WIN_HALF, SILL_Y, 2.45)
	for wx in [-6.2, 0.2]:
		_window(Vector3(wx, 0.0, HZB), back, WIN_HALF, UPPER_Y + SILL_Y - FLOOR_Y, UPPER_Y + 2.45 - FLOOR_Y)
	var left := Vector3(-1.0, 0.0, 0.0)
	_window(Vector3(HX0, 0.0, -3.7), left, WIN_HALF, SILL_Y, 2.45)
	_window(Vector3(HX0, 0.0, -3.7), left, WIN_HALF, UPPER_Y + SILL_Y - FLOOR_Y, UPPER_Y + 2.45 - FLOOR_Y)
	_window(Vector3(HX1, 0.0, -1.6), Vector3(1.0, 0.0, 0.0), WIN_HALF, UPPER_Y + SILL_Y - FLOOR_Y, UPPER_Y + 2.45 - FLOOR_Y)


func _ceiling_and_frame() -> void:
	var ix0 := HX0 + WT
	var ix1 := HX1 - WT
	var iz0 := HZB + WT
	var iz1 := HZF - WT
	# ground floor: a tiled floor on the plinth, the upper slab over it (its
	# underside the ceiling, its top the upper floor's planks), a ceiling up there
	_aabb("floor_tile", Vector3(ix0, FLOOR_Y - 0.02, iz0), Vector3(ix1, FLOOR_Y + 0.005, iz1))
	_aabb("ceiling", Vector3(ix0, WALL_TOP - 0.02, iz0), Vector3(ix1, WALL_TOP, iz1))
	_aabb("trim", Vector3(ix0, WALL_TOP, iz0), Vector3(ix1, UPPER_Y - 0.02, iz1))
	_aabb("floor_wood", Vector3(ix0, UPPER_Y - 0.02, iz0), Vector3(ix1, UPPER_Y, iz1))
	_col(Vector3((ix0 + ix1) * 0.5, (WALL_TOP + UPPER_Y) * 0.5, (iz0 + iz1) * 0.5), Vector3(ix1 - ix0, UPPER_Y - WALL_TOP, iz1 - iz0), Basis(), true)
	_aabb("ceiling", Vector3(ix0, UPPER_TOP - 0.03, iz0), Vector3(ix1, UPPER_TOP, iz1))
	_col(Vector3((ix0 + ix1) * 0.5, UPPER_TOP + 0.05, (iz0 + iz1) * 0.5), Vector3(ix1 - ix0, 0.1, iz1 - iz0))
	# skirting boards on both floors
	for y in [FLOOR_Y, UPPER_Y]:
		_aabb("wood_dark", Vector3(ix0, y, iz0), Vector3(ix1, y + 0.1, iz0 + 0.015))
		_aabb("wood_dark", Vector3(ix0, y, iz1 - 0.015), Vector3(ix1, y + 0.1, iz1))
		_aabb("wood_dark", Vector3(ix0, y, iz0), Vector3(ix0 + 0.015, y + 0.1, iz1))
		_aabb("wood_dark", Vector3(ix1 - 0.015, y, iz0), Vector3(ix1, y + 0.1, iz1))
	# the round columns that divide the ground floor's three bays (gian)
	for bx in [-4.6, -1.4]:
		for bz in [iz1 - 0.2, iz0 + 0.2]:
			_cyl("wood_dark", Vector3(bx, FLOOR_Y, bz), 0.1, WALL_TOP - FLOOR_Y, 12)
			_cyl("stone", Vector3(bx, FLOOR_Y, bz), 0.15, 0.08, 10)
			_col(Vector3(bx, (FLOOR_Y + WALL_TOP) * 0.5, bz), Vector3(0.22, WALL_TOP - FLOOR_Y, 0.22))
		_aabb("wood_dark", Vector3(bx - 0.08, WALL_TOP - 0.22, iz0), Vector3(bx + 0.08, WALL_TOP - 0.02, iz1))


# The verandah (hiên): round columns with base and capital from the plinth up
# to the balcony's slab, and the same columns again on the balcony up to the
# eave beam.
func _verandah() -> void:
	for cx in COLUMN_X:
		for lv in [[FLOOR_Y, WALL_TOP], [UPPER_Y, EAVE_Y - ROOF_T - 0.2]]:
			var y0: float = lv[0]
			var y1: float = lv[1]
			_aabb("trim", Vector3(cx - 0.18, y0, COLUMN_Z - 0.18), Vector3(cx + 0.18, y0 + 0.14, COLUMN_Z + 0.18))
			_cyl("trim", Vector3(cx, y0 + 0.14, COLUMN_Z), 0.13, y1 - y0 - 0.32, 14, Basis(), 0.115)
			_cyl("trim", Vector3(cx, y1 - 0.18, COLUMN_Z), 0.13, 0.08, 14, Basis(), 0.17)
			_aabb("trim", Vector3(cx - 0.2, y1 - 0.1, COLUMN_Z - 0.2), Vector3(cx + 0.2, y1, COLUMN_Z + 0.2))
			_col(Vector3(cx, (y0 + y1) * 0.5, COLUMN_Z), Vector3(0.3, y1 - y0, 0.3))
	# the eave beam the upper columns carry
	_aabb("trim", Vector3(HX0 - 0.15, EAVE_Y - ROOF_T - 0.2, COLUMN_Z - 0.16), Vector3(HX1 + 0.15, EAVE_Y - ROOF_T, COLUMN_Z + 0.16))


# Hip roof (mái ngói bốn mái): a closed shell — tiled top, timber underside,
# fascia round the eaves — plus mortar ridge and hip caps.
func _roof() -> void:
	var x0: float = EAVE[0]
	var z0: float = EAVE[1]
	var x1: float = EAVE[2]
	var z1: float = EAVE[3]
	var rx0: float = RIDGE_X[0]
	var rx1: float = RIDGE_X[1]
	for layer in [0, 1]:
		var dy := 0.0 if layer == 0 else -ROOF_T
		var key := "roof" if layer == 0 else "roof_under"
		var out := Vector3.UP if layer == 0 else Vector3.DOWN
		var st := _st_for(key)
		st.set_smooth_group(-1)
		var fl := Vector3(x0, EAVE_Y + dy, z1)
		var fr := Vector3(x1, EAVE_Y + dy, z1)
		var bl := Vector3(x0, EAVE_Y + dy, z0)
		var br := Vector3(x1, EAVE_Y + dy, z0)
		var rl := Vector3(rx0, RIDGE_Y + dy, RIDGE_Z)
		var rr := Vector3(rx1, RIDGE_Y + dy, RIDGE_Z)
		_quad(st, fl, fr, rr, rl, out)
		_quad(st, bl, br, rr, rl, out)
		_tri(st, fl, bl, rl, out)
		_tri(st, fr, br, rr, out)
	var st2 := _st_for("roof_under")
	st2.set_smooth_group(-1)
	var ring := [Vector3(x0, 0, z1), Vector3(x1, 0, z1), Vector3(x1, 0, z0), Vector3(x0, 0, z0)]
	for i in 4:
		var p: Vector3 = ring[i]
		var q: Vector3 = ring[(i + 1) % 4]
		var mid := (p + q) * 0.5
		var out := Vector3(mid.x - (x0 + x1) * 0.5, 0.0, mid.z - (z0 + z1) * 0.5)
		out = Vector3(signf(out.x), 0.0, 0.0) if absf(p.x - q.x) < 0.01 else Vector3(0.0, 0.0, signf(out.z))
		_quad(st2, p + Vector3(0, EAVE_Y - ROOF_T, 0), q + Vector3(0, EAVE_Y - ROOF_T, 0), q + Vector3(0, EAVE_Y, 0), p + Vector3(0, EAVE_Y, 0), out)
	# Ridge (bờ nóc) with slightly raised ends, and the four hip ridges.
	var rl2 := Vector3(rx0, RIDGE_Y, RIDGE_Z)
	var rr2 := Vector3(rx1, RIDGE_Y, RIDGE_Z)
	_box("ridge", (rl2 + rr2) * 0.5 + Vector3(0, 0.07, 0), Vector3(rx1 - rx0 + 0.3, 0.16, 0.26))
	for e in [[rl2, -1.0], [rr2, 1.0]]:
		var p: Vector3 = e[0]
		_box("ridge", p + Vector3(float(e[1]) * 0.22, 0.2, 0.0), Vector3(0.3, 0.14, 0.2), Basis(Vector3.BACK, float(e[1]) * 0.5))
	for c in [[Vector3(x0, EAVE_Y, z1), rl2], [Vector3(x0, EAVE_Y, z0), rl2], [Vector3(x1, EAVE_Y, z1), rr2], [Vector3(x1, EAVE_Y, z0), rr2]]:
		var a: Vector3 = c[0]
		var b: Vector3 = c[1]
		var d := b - a
		var fwd := d.normalized()
		var side := fwd.cross(Vector3.UP).normalized()
		var upv := side.cross(fwd).normalized()
		_box("ridge", (a + b) * 0.5 + upv * 0.05, Vector3(0.16, 0.12, d.length() + 0.05), Basis(side, upv, fwd))
	# colliders: the long slopes and the hips as tilted slabs under the tiles
	# (a technique's leap can land on the roof; it must not drop into the attic)
	for slope in [[z1, 1.0], [z0, -1.0]]:
		var ze: float = slope[0]
		var run: float = absf(ze - RIDGE_Z)
		var ang := atan2(RIDGE_Y - EAVE_Y, run)
		var c := Vector3((x0 + x1) * 0.5, (EAVE_Y + RIDGE_Y) * 0.5, (ze + RIDGE_Z) * 0.5)
		var basis := Basis(Vector3.RIGHT, float(slope[1]) * ang)
		_col(c - basis.y * 0.12, Vector3(x1 - x0, 0.24, run / cos(ang)), basis)
	for hip in [[x0, rx0, 1.0], [x1, rx1, -1.0]]: # normal tilted out over each end
		var xe: float = hip[0]
		var run: float = absf(xe - float(hip[1]))
		var ang := atan2(RIDGE_Y - EAVE_Y, run)
		var c := Vector3((xe + float(hip[1])) * 0.5, (EAVE_Y + RIDGE_Y) * 0.5, (z0 + z1) * 0.5)
		var basis := Basis(Vector3.BACK, float(hip[2]) * ang)
		_col(c - basis.y * 0.12, Vector3(run / cos(ang), 0.24, (z1 - z0) * 0.6), basis)


# The balcony over the verandah: a slab (floor collider), a vase balustrade on
# its three open sides and the floor the upper door opens onto.
func _balcony() -> void:
	var x0 := HX0 - 0.05
	var x1 := HX1 + 0.05
	var z0 := HZF
	var z1 := BALCONY_Z + 0.08
	_aabb("trim", Vector3(x0, WALL_TOP, z0), Vector3(x1, UPPER_Y - 0.02, z1))
	_aabb("floor_tile", Vector3(x0, UPPER_Y - 0.02, z0), Vector3(x1, UPPER_Y, z1))
	_col(Vector3((x0 + x1) * 0.5, (WALL_TOP + UPPER_Y) * 0.5, (z0 + z1) * 0.5), Vector3(x1 - x0, UPPER_Y - WALL_TOP, z1 - z0), Basis(), true)
	# the slab's edge as a moulded band
	_aabb("trim", Vector3(x0 - 0.06, WALL_TOP - 0.06, z1 - 0.02), Vector3(x1 + 0.06, WALL_TOP + 0.08, z1 + 0.06))
	var runs := [[Vector3(x0 + 0.1, 0.0, BALCONY_Z), Vector3(x1 - 0.1, 0.0, BALCONY_Z)],
		[Vector3(x0 + 0.1, 0.0, z0 + 0.12), Vector3(x0 + 0.1, 0.0, BALCONY_Z)],
		[Vector3(x1 - 0.1, 0.0, z0 + 0.12), Vector3(x1 - 0.1, 0.0, BALCONY_Z)]]
	for run in runs:
		_balustrade(run[0] + Vector3(0.0, UPPER_Y, 0.0), run[1] + Vector3(0.0, UPPER_Y, 0.0), 0.95)


# A vase balustrade from a to b (same height): plinth rail, turned balusters,
# a hand rail on top, piers at the ends, one collider along it.
func _balustrade(a: Vector3, b: Vector3, h: float) -> void:
	var d := b - a
	var length := d.length()
	var dir := d / length
	var side := Vector3(dir.z, 0.0, -dir.x) # (side, up, dir) right-handed
	var rot := Basis(side, Vector3.UP, dir)
	var mid := (a + b) * 0.5
	_box("trim", mid + Vector3(0.0, 0.06, 0.0), Vector3(0.2, 0.12, length), rot)
	_box("trim", mid + Vector3(0.0, h - 0.05, 0.0), Vector3(0.2, 0.1, length + 0.04), rot)
	var n := int(length / 0.2)
	for i in n:
		var p := a + dir * (length * (float(i) + 0.5) / float(n)) + Vector3(0.0, 0.12, 0.0)
		var bh := h - 0.22
		_cyl("trim", p, 0.035, bh * 0.25, 8, Basis(), 0.07)
		_cyl("trim", p + Vector3(0.0, bh * 0.25, 0.0), 0.07, bh * 0.3, 8, Basis(), 0.03)
		_cyl("trim", p + Vector3(0.0, bh * 0.55, 0.0), 0.03, bh * 0.45, 8, Basis(), 0.045)
	for e in [a, b]:
		_box("trim", e + Vector3(0.0, h * 0.5, 0.0), Vector3(0.24, h + 0.06, 0.24), rot)
	_col(mid + Vector3(0.0, h * 0.5 + 0.05, 0.0), Vector3(0.22, h + 0.1, length + 0.1), rot)


# White bands round the house at each floor line and under the eaves, and
# corner pilasters: what makes the ochre box read as a villa.
func _mouldings() -> void:
	var x0 := HX0 - 0.04
	var x1 := HX1 + 0.04
	var z0 := HZB - 0.04
	var z1 := HZF + 0.04
	for band in [[FLOOR_Y - 0.05, FLOOR_Y + 0.25, 0.03], [WALL_TOP, UPPER_Y + 0.05, 0.06], [UPPER_TOP - 0.3, UPPER_TOP, 0.08]]:
		var y0: float = band[0]
		var y1: float = band[1]
		var o: float = band[2]
		_aabb("trim", Vector3(x0 - o, y0, z0 - o), Vector3(x1 + o, y1, z0 + 0.02))
		_aabb("trim", Vector3(x0 - o, y0, z1 - 0.02), Vector3(x1 + o, y1, z1 + o))
		_aabb("trim", Vector3(x0 - o, y0, z0), Vector3(x0 + 0.02, y1, z1))
		_aabb("trim", Vector3(x1 - 0.02, y0, z0), Vector3(x1 + o, y1, z1))
	for c in [Vector2(x0, z0), Vector2(x1, z0), Vector2(x0, z1), Vector2(x1, z1)]:
		_aabb("trim", Vector3(c.x - 0.14, FLOOR_Y, c.y - 0.14), Vector3(c.x + 0.14, UPPER_TOP, c.y + 0.14))
	# the soffit under the overhang: closes the eaves (no light gap into the roof)
	_aabb("roof_under", Vector3(float(EAVE[0]), EAVE_Y - ROOF_T - 0.03, float(EAVE[1])), Vector3(float(EAVE[2]), EAVE_Y - ROOF_T, z0))
	_aabb("roof_under", Vector3(float(EAVE[0]), EAVE_Y - ROOF_T - 0.03, z1), Vector3(float(EAVE[2]), EAVE_Y - ROOF_T, float(EAVE[3])))
	_aabb("roof_under", Vector3(float(EAVE[0]), EAVE_Y - ROOF_T - 0.03, z0), Vector3(x0, EAVE_Y - ROOF_T, z1))
	_aabb("roof_under", Vector3(x1, EAVE_Y - ROOF_T - 0.03, z0), Vector3(float(EAVE[2]), EAVE_Y - ROOF_T, z1))


# The outside stair: brick treads on a masonry base up the right side to a
# landing on two pillars at the upper floor's side door; one smooth ramp
# collider under the treads (layer 1, FootIK finds the treads' drawn tops a few
# cm above it), a railing and its collider on the open side, the landing's
# floor and railings.
func _side_stair() -> void:
	var x0: float = STAIR_X[0]
	var x1: float = STAIR_X[1]
	var zf: float = STAIR_Z[0]
	var zh: float = STAIR_Z[1]
	var n := STAIR_STEPS
	var rise := UPPER_Y / float(n)
	var run := (zf - zh) / float(n)
	for i in n:
		var top := rise * float(i + 1)
		var za := zf - run * float(i + 1)
		var zb := zf - run * float(i)
		_aabb("plinth", Vector3(x0, top - 0.05, za), Vector3(x1, top, zb + 0.03))
		_aabb("villa", Vector3(x0 + 0.02, maxf(top - rise * 2.2, -0.05), za), Vector3(x1 - 0.02, top - 0.05, zb))
	# the sloped masonry side under the treads (both faces)
	for sx in [x0 + 0.02, x1 - 0.02]:
		_prism("villa", [Vector2(zf, -0.05), Vector2(zh, UPPER_Y - 0.2), Vector2(zh, -0.05)], sx - 0.01, sx + 0.01, 0)
	var a := Vector3(0.0, 0.0, zf + run * 0.5)
	var b := Vector3(0.0, UPPER_Y, zh)
	var along := b - a
	var nrm := Vector3(0.0, along.z, -along.y).normalized()
	if nrm.y < 0.0:
		nrm = -nrm
	var basis := Basis(Vector3.RIGHT, nrm, Vector3.RIGHT.cross(nrm).normalized())
	_col(Vector3((x0 + x1) * 0.5, 0.0, 0.0) + (a + b) * 0.5 - nrm * 0.15, Vector3(x1 - x0, 0.3, along.length()), basis, true)
	# the landing on its pillars
	var lx0: float = LANDING_X[0]
	var lx1: float = LANDING_X[1]
	var lz0: float = LANDING_Z[0]
	var lz1: float = LANDING_Z[1]
	_aabb("trim", Vector3(lx0, WALL_TOP, lz0), Vector3(lx1, UPPER_Y - 0.02, lz1))
	_aabb("floor_tile", Vector3(lx0, UPPER_Y - 0.02, lz0), Vector3(lx1, UPPER_Y, lz1))
	_col(Vector3((lx0 + lx1) * 0.5, (WALL_TOP + UPPER_Y) * 0.5, (lz0 + lz1) * 0.5), Vector3(lx1 - lx0, UPPER_Y - WALL_TOP, lz1 - lz0), Basis(), true)
	for pz in [lz0 + 0.18, lz1 - 0.18]:
		_aabb("villa", Vector3(lx1 - 0.36, -0.05, pz - 0.18), Vector3(lx1, WALL_TOP, pz + 0.18), true)
	# railings: up the stair's open side, round the landing
	var ra := Vector3(x1 - 0.08, 0.0, zf - run)
	var rb := Vector3(x1 - 0.08, UPPER_Y, zh)
	_rail_slope(ra + Vector3(0.0, rise, 0.0), rb, 0.95)
	_balustrade(Vector3(lx1 - 0.1, UPPER_Y, lz1), Vector3(lx1 - 0.1, UPPER_Y, lz0 + 0.1), 0.95)
	_balustrade(Vector3(lx1 - 0.1, UPPER_Y, lz0 + 0.1), Vector3(lx0 + 0.1, UPPER_Y, lz0 + 0.1), 0.95)


# A railing following a slope from a to b: square posts every ~0.9 m, a top
# rail and a mid rail, one sloped collider along it.
func _rail_slope(a: Vector3, b: Vector3, h: float) -> void:
	var d := b - a
	var n := maxi(2, int(d.length() / 0.9))
	for i in n + 1:
		var p := a + d * (float(i) / float(n))
		_aabb("wood_dark", p + Vector3(-0.04, 0.0, -0.04), p + Vector3(0.04, h, 0.04))
	_rod("wood_dark", a + Vector3(0.0, h, 0.0), b + Vector3(0.0, h, 0.0), 0.035, 8)
	_rod("wood_dark", a + Vector3(0.0, h * 0.5, 0.0), b + Vector3(0.0, h * 0.5, 0.0), 0.02, 6)
	var dir := d.normalized()
	var up := Vector3.UP - dir * Vector3.UP.dot(dir)
	var rot := Basis(up.normalized().cross(dir).normalized(), up.normalized(), dir)
	_col((a + b) * 0.5 + Vector3(0.0, h * 0.5 + 0.05, 0.0), Vector3(0.12, h + 0.1, d.length()), rot)


# --- Interior ---
func _altar() -> void:
	# Bàn thờ against the back wall of the centre bay (Meshy, in _furnish) and
	# the red lacquered board (hoành phi) over it.
	var z := HZB + WT
	_aabb("red", Vector3(DOOR_X - 0.75, 2.55, z), Vector3(DOOR_X + 0.75, 2.95, z + 0.03))
	_aabb("gold", Vector3(DOOR_X - 0.67, 2.62, z + 0.03), Vector3(DOOR_X + 0.67, 2.88, z + 0.035))
	_aabb("red", Vector3(DOOR_X - 0.6, 2.66, z + 0.035), Vector3(DOOR_X + 0.6, 2.84, z + 0.04))
func _chest_and_kitchen() -> void:
	var F := FLOOR_Y
	# Rương gỗ (the chest interaction) in the right bay.
	var x0 := 0.25
	var x1 := 1.15
	var z0 := HZB + WT + 0.08
	var z1 := z0 + 0.58
	_aabb("lacquer", Vector3(x0, F, z0), Vector3(x1, F + 0.48, z1), true)
	_aabb("wood_dark", Vector3(x0 - 0.02, F + 0.48, z0 - 0.02), Vector3(x1 + 0.02, F + 0.57, z1 + 0.02))
	for bx in [x0 + 0.15, x1 - 0.2]:
		_aabb("metal", Vector3(bx, F + 0.02, z1), Vector3(bx + 0.05, F + 0.575, z1 + 0.025))
	_aabb("brass", Vector3((x0 + x1) * 0.5 - 0.05, F + 0.38, z1 + 0.02), Vector3((x0 + x1) * 0.5 + 0.05, F + 0.5, z1 + 0.04))


# The rooms' furniture: Meshy pieces (assets/meshy/home, fit.json sizes) at
# their spots, each with the colliders of its own shape (MeshyFit.shapes).
# Ground floor: the sedge-mat bed (sập) where the child sleeps and Bà sits by
# at night, the altar, the carved tea set Bà sits on by day, a wardrobe, the
# kitchen counter and the fridge with its fan. Upstairs: Mẹ's canopy bed and
# wardrobe, the TV, the family table, the child's desk and bookcase, potted
# plants on the balcony.
const FURNITURE := [
	["plank_bed", -6.55, 0, -5.2, 90.0],
	["altar", -3.0, 0, -5.96, 0.0],
	["tea_set", -3.0, 0, -3.8, 0.0],
	["wardrobe", -7.27, 0, -2.0, 90.0],
	["kitchen_counter", 1.13, 0, -3.3, -90.0],
	["fridge_fan", 1.15, 0, -1.45, -90.0],
	["bed_wood", -6.2, 1, -5.37, 0.0],
	["wardrobe", -7.27, 1, -2.0, 90.0],
	["tv_cabinet", -3.0, 1, -6.06, 0.0],
	["dining_set", -3.5, 1, -3.7, 0.0],
	["study_desk", 0.2, 1, -1.32, 180.0],
	["class_cabinet", 1.3, 1, -3.3, -90.0], # glass-door bookcase with the globe
	["bonsai_pots", -6.3, 1, 0.8, 0.0],
	["bonsai_pots", 0.4, 1, 0.8, 0.0],
]


func _furnish() -> void:
	for f: Array in FURNITURE:
		var y := FLOOR_Y if int(f[2]) == 0 else UPPER_Y
		_meshy_piece(str(f[0]), Vector3(float(f[1]), y, float(f[3])), deg_to_rad(float(f[4])))


# One Meshy piece standing at `at` (its base centre, local), turned by yaw;
# its colliders go on the house body. Missing models leave the spot empty.
func _meshy_piece(name: String, at: Vector3, yaw: float) -> void:
	var mi := MeshyFit.instance(name)
	if mi == null:
		return
	var xf := Transform3D(Basis(Vector3.UP, yaw), at)
	mi.transform = xf
	root.add_child(mi)
	var bb: AABB = xf * (MeshyFit.fitted(name).aabb as AABB)
	furniture.append({"name": name, "c": bb.get_center(), "s": bb.size})
	for sh: Array in MeshyFit.shapes(name):
		var t: Transform3D = xf * (sh[0] as Transform3D)
		if sh[1] is BoxShape3D:
			_col(t.origin, (sh[1] as BoxShape3D).size, t.basis)
		elif body != null and sh[1] != null:
			var cs := CollisionShape3D.new()
			cs.shape = sh[1]
			cs.transform = t
			body.add_child(cs)


func _hanging_lamp() -> void:
	# one under each floor's ceiling
	for e in [[LAMP, WALL_TOP], [LAMP_UP, UPPER_TOP]]:
		var at: Vector3 = e[0]
		var cord_top: float = float(e[1]) - 0.03
		_cyl("rope", Vector3(at.x, at.y + 0.22, at.z), 0.006, cord_top - at.y - 0.22, 4)
		_cyl("shade", Vector3(at.x, at.y + 0.08, at.z), 0.2, 0.14, 14, Basis(), 0.04, false)
		_cyl("shade", Vector3(at.x, at.y + 0.08, at.z), 0.195, 0.135, 14, Basis(), 0.037, false, true)
		_cyl("bulb", Vector3(at.x, at.y + 0.02, at.z), 0.045, 0.08, 8)


func _register_lamp() -> void:
	lamp = _lamp_light("Home lamp", LAMP)
	lamp_up = _lamp_light("Home lamp upstairs", LAMP_UP)
	fill = _fill_light("Home daylight fill", Vector3(DOOR_X, WALL_TOP - 0.22, HZF - WT - 0.3))
	fill_up = _fill_light("Home daylight fill upstairs", Vector3(DOOR_X, UPPER_TOP - 0.22, HZF - WT - 0.3))
	var rl = game.realism if game != null and "realism" in game else null
	if rl != null and "lamps" in rl:
		for l in [lamp, lamp_up]:
			rl.lamps.append({"light": l, "energy": 1.8, "fire": false, "phase": 0.0})


# A real OmniLight (shadowed, so it can't leak through the walls or the floor)
# that the night cycle drives exactly like realism.lamps' own lights.
func _lamp_light(light_name: String, at: Vector3) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.name = light_name
	l.position = Vector3(at.x, at.y - 0.06, at.z)
	l.light_color = Color(1.0, 0.78, 0.5)
	l.omni_range = 6.5
	l.omni_attenuation = 1.3
	l.light_energy = 0.0
	l.shadow_enabled = true
	# final-review I4: fades out with distance; its 6-pass shadow only nearby
	l.distance_fade_enabled = true
	l.distance_fade_begin = 20.0
	l.distance_fade_length = 5.0
	l.distance_fade_shadow = 25.0
	l.visible = false
	root.add_child(l)
	return l


# Daylight bounce through the doors and windows (no shadow pass: see `fill`).
func _fill_light(light_name: String, at: Vector3) -> OmniLight3D:
	var f := OmniLight3D.new()
	f.name = light_name
	f.position = at
	f.light_color = Color(1.0, 0.96, 0.9)
	f.omni_range = 7.5
	f.omni_attenuation = 0.6
	f.light_size = 0.0
	f.light_energy = FILL_DAY
	f.light_specular = 0.2
	f.shadow_enabled = false
	f.distance_fade_enabled = true
	f.distance_fade_begin = 25.0
	f.distance_fade_length = 8.0
	root.add_child(f)
	return f


# --- Outside ---

func _yard_and_plot() -> void:
	# Sân gạch in front, a short brick path out of the gate, the cleared plot.
	_aabb("yard", Vector3(PLINTH[0], -0.08, PLINTH[3]), Vector3(PLINTH[2], 0.03, FENCE_ZF - 0.08))
	_aabb("yard", Vector3(DOOR_X - GATE_HALF + 0.1, -0.08, FENCE_ZF - 0.08), Vector3(DOOR_X + GATE_HALF - 0.1, 0.02, FENCE_ZF + 0.85))
	_aabb("soil", Vector3(VEG_PLOT[0], -0.08, VEG_PLOT[1]), Vector3(VEG_PLOT[2], 0.025, VEG_PLOT[3]))
	# A low brick edging between the yard and the plot.
	_aabb("stone", Vector3(PLINTH[2] + 0.02, -0.05, PLINTH[3]), Vector3(PLINTH[2] + 0.12, 0.08, FENCE_ZF - 0.1))


func _fence_and_gate() -> void:
	# Hàng rào tre: posts, two rails and dense vertical bamboo.
	var h := 1.2
	var gx0 := DOOR_X - GATE_HALF
	var gx1 := DOOR_X + GATE_HALF
	var runs := [
		[Vector3(-FENCE_X, 0, FENCE_ZF), Vector3(gx0 - 0.2, 0, FENCE_ZF)],
		[Vector3(gx1 + 0.2, 0, FENCE_ZF), Vector3(FENCE_X, 0, FENCE_ZF)],
		[Vector3(-FENCE_X, 0, FENCE_ZB), Vector3(FENCE_X, 0, FENCE_ZB)],
		[Vector3(-FENCE_X, 0, FENCE_ZB), Vector3(-FENCE_X, 0, FENCE_ZF)],
		[Vector3(FENCE_X, 0, FENCE_ZB), Vector3(FENCE_X, 0, FENCE_ZF)],
	]
	var ri := 0
	for run in runs:
		var a: Vector3 = run[0]
		var b: Vector3 = run[1]
		var d := b - a
		var length := d.length()
		var dir := d / length
		var posts := int(ceil(length / 1.6))
		var is_side: bool = absf(d.x) < 0.01
		for i in posts + 1:
			if is_side and (i == 0 or i == posts):
				continue # the corner posts belong to the front/back runs
			var p := a + dir * (length * float(i) / float(posts))
			_cyl("bamboo", p + Vector3(0, -0.05, 0), 0.05, h + 0.2, 8)
		for ry in [0.4, 0.95]:
			_rod("bamboo", a + Vector3(0, ry, 0), b + Vector3(0, ry, 0), 0.028)
		var n := int(length / 0.13)
		for i in n:
			var t := (float(i) + 0.5) / float(n)
			var jit := _hash(float(i), float(ri))
			var p := a + dir * (length * t) + dir.cross(Vector3.UP) * (0.03 if i % 2 == 0 else -0.03)
			_cyl("bamboo", p + Vector3(0, -0.05, 0), 0.02, h - 0.05 + jit * 0.15, 5, Basis(), -1.0, true)
		var c := (a + b) * 0.5
		var size := Vector3(absf(d.x) + 0.12, h + 0.2, absf(d.z) + 0.12)
		_col(c + Vector3(0, (h + 0.2) * 0.5 - 0.05, 0), size)
		ri += 1
	# Cổng: two lime-washed brick pillars, a beam and a little tiled roof.
	for px in [gx0 - 0.17, gx1 + 0.17]:
		_aabb("plaster", Vector3(px - 0.17, -0.05, FENCE_ZF - 0.17), Vector3(px + 0.17, 2.0, FENCE_ZF + 0.17), true)
		_aabb("stone", Vector3(px - 0.2, 2.0, FENCE_ZF - 0.2), Vector3(px + 0.2, 2.08, FENCE_ZF + 0.2))
	_aabb("wood_dark", Vector3(gx0 - 0.4, 2.08, FENCE_ZF - 0.08), Vector3(gx1 + 0.4, 2.2, FENCE_ZF + 0.08))
	for s in [-1.0, 1.0]:
		var ang: float = 0.45
		var half := 0.42
		var c := Vector3(DOOR_X, 2.36 - sin(ang) * half * 0.5, FENCE_ZF + s * cos(ang) * half * 0.5)
		_box("roof", c, Vector3(gx1 - gx0 + 1.1, 0.06, half), Basis(Vector3.RIGHT, s * ang))
	_box("ridge", Vector3(DOOR_X, 2.39, FENCE_ZF), Vector3(gx1 - gx0 + 1.15, 0.08, 0.12))


func _well() -> void:
	# Giếng: stone shaft, dark water, wooden windlass frame, rope and bucket.
	var c := Vector3(-6.5, 0.0, 4.7)
	_ring("stone", c + Vector3(0, -0.05, 0), 0.62, 0.47, 0.8, 18)
	_cyl("water", c + Vector3(0, 0.0, 0), 0.47, 0.32, 14)
	_col(c + Vector3(0, 0.4, 0), Vector3(1.24, 0.9, 1.24))
	for sx in [-0.72, 0.72]:
		_aabb("wood_dark", c + Vector3(sx - 0.05, -0.05, -0.05), c + Vector3(sx + 0.05, 1.75, 0.05), true)
	_rod("wood", c + Vector3(-0.77, 1.5, 0), c + Vector3(0.77, 1.5, 0), 0.05, 8)
	_rod("rope", c + Vector3(0.1, 1.46, 0), c + Vector3(0.1, 0.98, 0), 0.008, 4)
	_cyl("metal", c + Vector3(0.1, 0.78, 0), 0.12, 0.2, 12, Basis(), 0.14)
	_rod("metal", c + Vector3(-0.03, 0.98, 0), c + Vector3(0.23, 0.98, 0), 0.008, 4)
	# Stone wash slab and a spare bucket on the ground.
	_aabb("stone", c + Vector3(0.75, -0.05, -0.35), c + Vector3(1.45, 0.08, 0.35))
	_cyl("metal", c + Vector3(1.0, 0.08, 0.1), 0.13, 0.22, 12, Basis(), 0.15)


func _clothes_line() -> void:
	var a := Vector3(3.9, 0.0, -1.3) # clear of the outside stair's railing
	var b := Vector3(7.8, 0.0, -1.3)
	for p in [a, b]:
		_cyl("bamboo", p + Vector3(0, -0.05, 0), 0.04, 1.95, 8)
		_col(p + Vector3(0, 0.95, 0), Vector3(0.1, 1.9, 0.1))
	_rod("rope", a + Vector3(0, 1.82, 0), b + Vector3(0, 1.82, 0), 0.007, 4)
	# Shirts hung by the shoulders (body + sleeves), trousers, a towel.
	var y := 1.815
	for sh in [["cloth_white", 4.37], ["cloth_blue", 5.68]]:
		var x: float = sh[1]
		_aabb(sh[0], Vector3(x - 0.22, y - 0.6, -1.315), Vector3(x + 0.22, y, -1.285))
		_aabb(sh[0], Vector3(x - 0.44, y - 0.24, -1.312), Vector3(x + 0.44, y, -1.288))
	for leg in [-1.0, 1.0]:
		_aabb("cloth_brown", Vector3(5.04 + leg * 0.1 - 0.09, y - 0.85, -1.312), Vector3(5.04 + leg * 0.1 + 0.09, y - 0.12, -1.288))
	_aabb("cloth_brown", Vector3(4.85, y - 0.14, -1.315), Vector3(5.23, y, -1.285))
	_aabb("cloth_rose", Vector3(6.3, y - 0.5, -1.312), Vector3(6.85, y, -1.288))
	_aabb("cloth_white", Vector3(7.05, y - 0.35, -1.312), Vector3(7.45, y, -1.288))


func _haystack() -> void:
	# Đống rơm round a centre pole behind the vegetable plot.
	var c := HAY_LOCAL
	var prof := [[-0.05, 0.95], [0.5, 1.08], [1.1, 1.12], [1.55, 0.98], [1.95, 0.7], [2.25, 0.36], [2.42, 0.06]]
	for i in prof.size() - 1:
		var y0: float = prof[i][0]
		var y1: float = prof[i + 1][0]
		_cyl("straw", c + Vector3(0, y0, 0), float(prof[i][1]), y1 - y0, 18, Basis(), float(prof[i + 1][1]), i == prof.size() - 2)
	_cyl("bamboo", c + Vector3(0, 1.0, 0), 0.04, 2.1, 6)
	_col(c + Vector3(0, 1.0, 0), Vector3(1.9, 2.0, 1.9))
