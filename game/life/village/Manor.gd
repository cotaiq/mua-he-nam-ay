extends Node3D
# game/life/Manor.gd — Dinh thự hoang, the ruined five-storey manor east of
# the fields (legacy-three/dist/manor.js draws it; scene.json only carries its
# walls as colliders), made physical:
#
# - floors: a slab collider under every drawn storey slab (3, 6, 9, 12 m),
#   the roof (15 m) over the south half and the east strip (the north-west
#   quarter has collapsed), and the stairwell landings (south: storeys 0-12,
#   north: 0-15, the north one also covering the slot the export left open
#   between the top step and the landing slab, which is drawn in here too);
# - stairs: each flight of 10 drawn steps (0.3 m up per 0.94 m) gets one
#   tilted box ramp (17.7 degrees) through the middle of every step (the
#   drawn tread is never more than 15 cm above or below it). The ramps live
#   on their own physics layer (RAMP_LAYER, which the player's capsule
#   collides with) so FootIK's rays pass through them and stand the feet on
#   the drawn treads (copied onto the ray-only ground-cover layer);
# - ground(): the analytic floor/ramp height, the same surfaces as the
#   colliders, which SceneRebuilder._manor_ground() returns;
# - railings where a landing ends over the shaft, colliders for the headers
#   over every doorway on every storey, the pitched roof, the gables and the
#   chimney, and the rubble crates in each room;
# - the way in: the rising-damp band drawn (and collided) across the front
#   doorway is cut open, and two wall ends that shut the rooms off from each
#   other (the entrance faced the end of an east-west partition, and the
#   partition ran straight through the doorway meant to join the west and
#   east rooms) are cut back, drawn and collided;
# - doors: hinged, creaking wooden leaves (AnimatableBody3D) in the front
#   doorway and in the two partition doorways of every storey, E to open or
#   close (SceneRebuilder asks prompt()/interact()/nearest_dist());
# - light: a few flickering candles per storey and dusty light shafts through
#   the boarded windows by day; at night only a faint cold candle glows.

const R = preload("res://Realism.gd")

const FH := 3.0 # storey height
const ROOF_Y := 15.0
const RISE := 0.3 # per step
const RUN := 0.94 # per step
const STEPS := 10
const FLIGHT_S := -94.3 # south end of every flight
const FLIGHT_N := -84.9 # north end
const SLOPE := RISE / RUN # tan(17.7 degrees)
const LEAD := RUN * 0.5 # the ramp reaches its landing half a step out from the flight
const WEST_LANE := Vector2(69.9, 71.81) # x span: climbs north from storeys 0, 2, 4
const EAST_LANE := Vector2(71.99, 73.65) # climbs south from storeys 1, 3
const WEST_BASES := [0.0, 6.0, 12.0]
const EAST_BASES := [3.0, 9.0]
const STAIR_X := 69.6 # rooms west of this, stairwell east
const LAND_X := Vector2(69.75, 73.85) # the landings' drawn x span
const RAMP_LAYER := 1 << 12 # physics layer 13: stair ramps (the player collides; FootIK's rays don't)
const GROUND_COVER_LAYER := 1 << 18 # GroundCover.LAYER: ray-only drawn ground

# The doorways with a door (x0, z0, x1, z1 of the opening; floors it has a door on;
# leaves: 1 or 2). The front door is in the west wall, the others in the
# east-west partition (z = -89.2) on every storey.
const DOORWAYS := [
	{"id": "front", "rect": [52.0, -89.9, 52.35, -88.5], "floors": [0.0], "leaves": 2},
	{"id": "west", "rect": [56.2, -89.35, 57.4, -89.05], "floors": [0.0, 3.0, 6.0, 9.0, 12.0], "leaves": 1},
	{"id": "east", "rect": [65.0, -89.35, 66.4, -89.05], "floors": [0.0, 3.0, 6.0, 9.0, 12.0], "leaves": 2},
]
# Every header (lintel) the manor draws over a doorway, on each storey.
const HEADERS := [[52.0, -89.9, 52.35, -88.5], [60.85, -89.9, 61.15, -88.5], [56.2, -89.35, 57.4, -89.05], [65.0, -89.35, 66.4, -89.05], [69.45, -95.7, 69.9, -94.1], [69.45, -84.7, 69.9, -83.3]]
const DOOR_H := 2.14
const DOOR_OPEN_DEG := 96.0
const DOOR_TIME := 1.05 # s for a full swing
const DOOR_REACH := 1.8 # E range, flat m from the doorway centre
const MANOR_CENTRE := Vector3(63.0, 0.0, -89.0)
const NEAR := 40.0 # the lights and doors run while the player is this close

var game
var doors: Array = [] # {id, floor, centre, leaves: [{pivot, body, closed_yaw}], open, amount, sign, audio}
var lights: Array = [] # {light, floor, base, phase, day, night, flame}
var shafts: Array = [] # day-only light shaft meshes
var leaks: Array = [] # day-only window fill lights
var body: StaticBody3D # layer 1: slabs, landings, railings, headers, roof
var ramp_body: StaticBody3D # RAMP_LAYER: the stair ramps
var cover_body: StaticBody3D # ray-only: the drawn treads for FootIK
var _creak_open: AudioStreamWAV
var _creak_close: AudioStreamWAV
var _mats := {}
var _t := 0.0
var _near := false


# ------------------------------------------------------------ pure geometry

# The west-lane ramp of the flight from `base` (it climbs north): `base` at
# half a step onto the south landing, base + 3 at half a step short of the
# north end, flat (the top step) from there to the north landing.
static func west_ramp(z: float, base: float) -> float:
	return clampf(base + (z - (FLIGHT_S - LEAD)) * SLOPE, base, base + FH)


# The east-lane ramp of the flight from `base` (it climbs south).
static func east_ramp(z: float, base: float) -> float:
	return clampf(base + ((FLIGHT_N + LEAD) - z) * SLOPE, base, base + FH)


# The drawn step under z in a flight from `base` (north: the west lane).
static func tread_top(z: float, base: float, north: bool) -> float:
	if north:
		return base + float(clampi(int(ceil((z - FLIGHT_S) / RUN)), 1, STEPS)) * RISE
	return base + FH - float(clampi(int(floor((z - FLIGHT_S) / RUN)), 0, STEPS - 1)) * RISE


# The manor's walkable surface under (x, z) for someone at ref_y: the highest
# floor, landing or ramp no more than 0.55 m over ref_y, -INF outside the
# manor (or in the wall between the stair lanes). The same surfaces as the
# colliders (a ramp, not the drawn steps, on the stairs).
static func ground(x: float, z: float, ref_y: float) -> float:
	if x < 52.3 or x > 73.7 or z < -95.7 or z > -82.3:
		return -INF
	var cands: Array = []
	if x < STAIR_X:
		cands = [0.0, 3.0, 6.0, 9.0, 12.0]
		if z < -89.2 or x > 61.0:
			cands.append(ROOF_Y)
	elif x >= 71.81 and x <= 71.99 and z > FLIGHT_S and z < FLIGHT_N:
		return -INF # the wall between the lanes
	else:
		if z <= FLIGHT_S:
			cands = [0.0, 3.0, 6.0, 9.0, 12.0]
		elif z >= FLIGHT_N:
			cands = [0.0, 3.0, 6.0, 9.0, 12.0, ROOF_Y]
		if x < 71.81:
			if z > FLIGHT_S - LEAD and z < FLIGHT_N:
				for b in WEST_BASES:
					cands.append(west_ramp(z, b))
		elif z > FLIGHT_S and z < FLIGHT_N + LEAD:
			for b in EAST_BASES:
				cands.append(east_ramp(z, b))
	var best := -INF
	for h in cands:
		if h <= ref_y + 0.55 and h > best:
			best = h
	return best


# Which storey (0-5, 5 = the roof) a height is on.
static func storey(y: float) -> int:
	return clampi(int(floor((y + 0.5) / FH)), 0, 5)


# ------------------------------------------------------------ setup

func setup(g) -> void:
	game = g
	name = "Manor"
	body = _static_body("ManorPhysics", 1)
	ramp_body = _static_body("ManorStairRamps", RAMP_LAYER)
	cover_body = _static_body("ManorStairTreads", GROUND_COVER_LAYER)
	if game.player != null:
		game.player.collision_mask |= RAMP_LAYER
	_grass_exclusion()
	_remove_planks()
	_cut_drawn()
	_floors()
	_stairs()
	_railings()
	_headers()
	_roof_pieces()
	_crates()
	_floor_finish()
	_wall_dressing()
	_furniture()
	_cobwebs()
	# after the dressing: the openings cut its brick patches and grime too
	preload("res://game/life/village/ManorBreach.gd").apply(self)
	_dust_motes()
	_creak_open = make_creak(0.95, false)
	_creak_close = make_creak(0.8, true)
	_doors()
	_lights()
	_story_props()


# --- Plan 6 (S7): the legend "Ánh đèn trong dinh thự hoang" (assets/data/stories/dinh_thu.json).
# The old well in the yard and the family book on a table (game/story/props/Gieng.gd, GiaPha.gd)
# are made here, and the manor's boss (Oan hồn) is the legend's fight: while the legend is on and
# has not reached that step the boss does not appear (Enemies asks boss_allowed()), and when the
# fight is the step the story is on it comes back even if it was freed before (rematch). Its
# defeat sends the quest "win oan_hon" through the quest tracker (Boss.gd). ---

const StoryGieng = preload("res://game/story/props/Gieng.gd")
const StoryGiaPha = preload("res://game/story/props/GiaPha.gd")

var well = null
var book = null
var _story_t := 0.0
var _rematch_armed := true


func _story_props() -> void:
	var rl = game.realism if game != null and "realism" in game else null
	if rl != null and rl.grass != null and "exclusions" in rl.grass:
		for r in StoryGieng.grass_rects():
			rl.grass.exclusions.append(r)
	well = StoryGieng.new().setup(game)
	add_child(well)
	book = StoryGiaPha.new().setup(game)
	add_child(book)


# May the boss appear now? (Enemies.gd asks before it spawns it.)
func boss_allowed() -> bool:
	return bool(StoryGieng.boss_gate(StoryGieng.states(game)).allowed)


# Once a second: when the legend's fight is the step it is on, the boss can be fought again.
# While the quest is still on its first sub-step (go_to the manor) a freed boss does not count (the
# win event would be dropped): it is brought back, and the once-per-fight arm stays armed. On the
# win sub-step it happens once only, so the boss that has just been freed does not come back while
# its win event is on the way to the quest book; armed again when the story leaves the fight.
func _story_sync(delta: float) -> void:
	_story_t += delta
	if _story_t < 1.0:
		return
	_story_t = 0.0
	if game == null or game.get("enemies") == null or game.get("service") == null:
		return
	var gate: Dictionary = StoryGieng.boss_gate(StoryGieng.states(game))
	if not bool(gate.rematch):
		_rematch_armed = true
		return
	if int(gate.get("substep", 0)) < 1:
		_rematch_armed = true
		if game.enemies.boss_defeated:
			game.enemies.boss_defeated = false
		return
	if _rematch_armed:
		_rematch_armed = false
		if game.enemies.boss_defeated:
			game.enemies.boss_defeated = false


# ------------------------------------------------------------ interior dressing
# (controller review 2026-09-27: the ground floor showed the outdoor lawn
# with nothing underfoot, walls were bare grey, and the drawn set dressing
# was four loose planks per room lying at random angles.)

# Nothing grows inside the footprint any more: RealismGrass checks this
# exclusion before placing a blade (game/life/HouseBuilder.gd does the same
# for Nhà em). This alone stops the lawn showing on the ground floor and
# through every stair gap.
func _grass_exclusion() -> void:
	var rl = game.realism if game != null and "realism" in game else null
	if rl != null and rl.grass != null and "exclusions" in rl.grass:
		rl.grass.exclusions.append(Rect2(51.85, -96.2, 74.15 - 51.85, -81.75 - (-96.2)))


# The drawn interior decay (legacy-three/dist/manor.js) scattered four loose
# plank boxes per room per storey at random angles right across the floor.
# Editing that geometry in place (surgery on the shared exported meshes,
# the way _cut_drawn() cuts the damp band) turned out unsafe here: the
# planks are not reliably isolated triangle runs, so a first attempt at
# cutting them by shape corrupted unrelated geometry (2155 "planks" removed
# and several meshes failed to rebuild). Only hide whole small standalone
# mesh nodes whose OWN full AABB (not a triangle subset) matches a single
# plank box, which cannot touch anything else's geometry; _furniture() below
# puts proper wreckage over what is left.
func _remove_planks() -> void:
	var hidden := 0
	for i in range(560, 700):
		var mi := _drawn("mesh_%d" % i)
		if mi == null or mi.mesh == null:
			continue
		var box: AABB = mi.global_transform * mi.get_aabb()
		if box.size.y > 0.04 and box.size.y < 0.16 and box.size.x < 2.1 and box.size.z < 2.1 and minf(box.size.x, box.size.z) > 0.12 and box.position.y < 13.0:
			mi.visible = false
			hidden += 1
	print("MANOR: hid %d stray-plank mesh nodes" % hidden)


const FLOOR_PALETTE := [Color(0.62, 0.4, 0.3), Color(0.7, 0.65, 0.55), Color(0.35, 0.44, 0.44), Color(0.56, 0.48, 0.36)]

# Old patterned cement tile (gạch bông), worn and cracked, over every storey
# (the ground floor's slab included): a coarse grid so tile count stays
# modest, coloured per cell from a small palette with the odd missing tile
# (bare grey screed) and a darker wear tint.
func _floor_finish() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var x0 := 52.05
	var x1 := STAIR_X
	var z0 := -95.75
	var z1 := -82.25
	var cell := 1.1
	var nx := int(ceil((x1 - x0) / cell))
	var nz := int(ceil((z1 - z0) / cell))
	for y in [0.0, 3.0, 6.0, 9.0, 12.0]:
		for ix in nx:
			for iz in nz:
				var cx0 := x0 + ix * cell
				var cz0 := z0 + iz * cell
				var cx1 := minf(cx0 + cell, x1)
				var cz1 := minf(cz0 + cell, z1)
				var h := _hash(cx0 + y, cz0 - y)
				var col: Color = FLOOR_PALETTE[int(h * FLOOR_PALETTE.size()) % FLOOR_PALETTE.size()]
				if h < 0.12: # a missing tile: bare grey screed
					col = Color(0.4, 0.39, 0.37)
				var wear := 0.6 + 0.4 * _hash(cz0 + y, cx0)
				_mesh_box(st, Vector3(cx0, y - 0.02, cz0), Vector3(cx1, y, cz1), col * wear)
	_add_mesh("FloorFinish", st, _wood_mat("tile_floor"))


const WALL_FACES := [
	{"axis": "x", "fixed": 52.02, "lo": -95.7, "hi": -82.3, "n": 1.0}, # west facade, inside face
	{"axis": "z", "fixed": -89.18, "lo": 54.2, "hi": 56.2, "n": 1.0}, # west partition
	{"axis": "z", "fixed": -89.18, "lo": 57.4, "hi": 59.9, "n": 1.0}, # east partition, west half
	{"axis": "z", "fixed": -89.18, "lo": 62.1, "hi": 65.0, "n": 1.0}, # east partition, east half
]

# Peeling lime-wash over brick, water stains under the leaking roof and moss
# creeping up from the damp floor, scattered along the known interior walls
# on every storey.
func _wall_dressing() -> void:
	var brick_st := SurfaceTool.new()
	brick_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var grime_st := SurfaceTool.new()
	grime_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for wf in WALL_FACES:
		var span: float = wf.hi - wf.lo
		var patches := maxi(1, int(span / 1.5))
		for i in 5: # storeys 0-4
			var fy: float = i * FH
			for k in patches:
				var t := (float(k) + 0.5) / float(patches)
				var c: float = float(wf.lo) + span * t + (_hash(fy, float(wf.fixed) + k * 3.1) - 0.5) * 0.5
				var seed := _hash(c * 1.7, fy + k)
				if seed < 0.4: # exposed brick where the plaster fell away
					_wall_box(brick_st, wf, c, fy + 0.4 + seed * 1.6, 0.6 + seed * 0.5, 0.7 + seed * 0.6, Color(0.5, 0.28, 0.2) * (0.8 + 0.3 * seed))
				elif seed < 0.7: # a water stain streaking down from the leaking roof
					_wall_box(grime_st, wf, c, fy + FH * 0.5, FH - 0.3, 0.3 + seed * 0.25, Color(0.24, 0.24, 0.21))
				else: # moss up from the damp floor
					_wall_box(grime_st, wf, c, fy + 0.25 + seed * 0.3, 0.5 + seed * 0.6, 0.5 + seed * 0.4, Color(0.27, 0.35, 0.17))
	_add_mesh("WallBrick", brick_st, _wood_mat("brick"))
	_add_mesh("WallGrime", grime_st, _wood_mat("wall_patch"))


# One shallow patch flush against a wall face (`wf`: fixed axis/coordinate,
# normal sign), centred on the free coordinate `c`, `cy` its vertical centre.
func _wall_box(st: SurfaceTool, wf: Dictionary, c: float, cy: float, h: float, w: float, col: Color) -> void:
	var d := 0.02
	var fixed: float = wf.fixed
	var other: float = fixed + d * float(wf.n)
	var lo: Vector3
	var hi: Vector3
	if wf.axis == "x":
		lo = Vector3(minf(fixed, other), cy - h * 0.5, c - w * 0.5)
		hi = Vector3(maxf(fixed, other), cy + h * 0.5, c + w * 0.5)
	else:
		lo = Vector3(c - w * 0.5, cy - h * 0.5, minf(fixed, other))
		hi = Vector3(c + w * 0.5, cy + h * 0.5, maxf(fixed, other))
	_mesh_box(st, lo, hi, col)


const ROOMS := [Vector2(56.6, -92.4), Vector2(56.6, -85.8), Vector2(65.3, -92.4), Vector2(65.3, -85.8)]

# Broken furniture, a fallen beam and scattered paper in every room on
# storeys 0-3 (modest, shared materials): the routes to the doors and the
# stairwell are never touched, only the room interiors around each centre.
func _furniture() -> void:
	var wood_st := SurfaceTool.new()
	wood_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var paper_st := SurfaceTool.new()
	paper_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 4: # the roof has its own set dressing (chimney, rubble, ridge)
		var fy := i * FH
		for ri in ROOMS.size():
			var r: Vector2 = ROOMS[ri]
			var h := _hash(fy + ri, r.x + r.y)
			var cx: float = r.x + (h - 0.5) * 1.6
			var cz: float = r.y + (_hash(r.y, fy + ri * 1.3) - 0.5) * 1.0
			match int(h * 4.0) % 4:
				0: _chair(wood_st, cx, fy, cz, h)
				1: _table(wood_st, cx, fy, cz, h)
				2: _wardrobe(wood_st, cx, fy, cz, h)
				_: _bed_frame(wood_st, cx, fy, cz, h)
			if h < 0.55:
				_paper_scatter(paper_st, cx + 1.1, fy, cz - 0.7, h)
		_beam(wood_st, fy, ri_seed(fy))
	_add_mesh("Furniture", wood_st, _wood_mat("wood_old"))
	_add_mesh("Paper", paper_st, _wood_mat("paper"))
	_portraits()


static func ri_seed(fy: float) -> float:
	return _hash(fy, 3.14)


# An overturned chair: the seat toppled onto its side, legs pointing out.
func _chair(st: SurfaceTool, x: float, y: float, z: float, h: float) -> void:
	var col := Color(0.32, 0.22, 0.14) * (0.85 + 0.25 * h)
	var yaw := h * TAU
	var b := Basis(Vector3.UP, yaw)
	_mesh_obox(st, Vector3(x, y + 0.18, z), Vector3(0.4, 0.05, 0.4), Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, deg_to_rad(80.0)), col) # seat, fallen on its edge
	_mesh_obox(st, Vector3(x, y + 0.44, z) + b * Vector3(0.0, 0.0, -0.16), Vector3(0.4, 0.5, 0.04), Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, deg_to_rad(80.0)), col) # backrest
	for lx in [-0.16, 0.16]:
		var lp: Vector3 = Vector3(x, y + 0.2, z) + b * Vector3(lx, 0.0, 0.35)
		_mesh_obox(st, lp, Vector3(0.04, 0.42, 0.04), Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, deg_to_rad(80.0)), col)


# A table with one leg broken off and the top tipped.
func _table(st: SurfaceTool, x: float, y: float, z: float, h: float) -> void:
	var col := Color(0.3, 0.2, 0.13) * (0.85 + 0.25 * h)
	var tilt := deg_to_rad(6.0 + h * 10.0)
	var b := Basis(Vector3.UP, h * TAU) * Basis(Vector3.RIGHT, tilt)
	_mesh_obox(st, Vector3(x, y + 0.72, z), Vector3(1.1, 0.05, 0.7), b, col)
	var corners := [Vector3(-0.5, -0.36, -0.3), Vector3(0.5, -0.36, -0.3), Vector3(-0.5, -0.36, 0.3)] # the 4th leg is missing
	for c in corners:
		_mesh_obox(st, Vector3(x, y + 0.72, z) + b * c, Vector3(0.06, 0.72, 0.06), b, col * 0.9)


# A standing wardrobe with its door hanging ajar.
func _wardrobe(st: SurfaceTool, x: float, y: float, z: float, h: float) -> void:
	var col := Color(0.22, 0.15, 0.1) * (0.85 + 0.2 * h)
	var yaw: float = floor(h * 4.0) * (PI * 0.5)
	var b := Basis(Vector3.UP, yaw)
	_mesh_obox(st, Vector3(x, y + 0.95, z), Vector3(0.9, 1.9, 0.5), b, col)
	var door_yaw: float = yaw + deg_to_rad(35.0 + h * 30.0)
	var hinge: Vector3 = Vector3(x, y + 0.95, z) + b * Vector3(-0.43, 0.0, 0.24)
	_mesh_obox(st, hinge + Basis(Vector3.UP, door_yaw) * Vector3(0.2, 0.0, 0.0), Vector3(0.42, 1.7, 0.03), Basis(Vector3.UP, door_yaw), col * 1.1)


# A bare bed frame (the mattress and slats long rotted away): a rectangular
# rail on four posts.
func _bed_frame(st: SurfaceTool, x: float, y: float, z: float, h: float) -> void:
	var col := Color(0.28, 0.19, 0.12) * (0.85 + 0.2 * h)
	var yaw: float = floor(h * 4.0) * (PI * 0.5)
	var b := Basis(Vector3.UP, yaw)
	var hw := 0.55
	var hd := 0.95
	for sx in [-1.0, 1.0]:
		_mesh_obox(st, Vector3(x, y + 0.28, z) + b * Vector3(sx * hw, 0.0, 0.0), Vector3(0.05, 0.06, hd * 2.0), b, col)
	for sz in [-1.0, 1.0]:
		_mesh_obox(st, Vector3(x, y + 0.28, z) + b * Vector3(0.0, 0.0, sz * hd), Vector3(hw * 2.0, 0.06, 0.05), b, col)
	for c in [Vector3(-hw, 0.0, -hd), Vector3(hw, 0.0, -hd), Vector3(-hw, 0.0, hd), Vector3(hw, 0.0, hd)]:
		_mesh_obox(st, Vector3(x, y + 0.28, z) + b * c, Vector3(0.06, 0.56, 0.06), b, col * 0.95)


# A few sheets of old paper blown into a corner.
func _paper_scatter(st: SurfaceTool, x: float, y: float, z: float, h: float) -> void:
	for k in 3:
		var a := (h + k * 0.31) * TAU
		var p := Vector3(x + cos(a) * 0.15 * k, y + 0.01 + k * 0.006, z + sin(a) * 0.15 * k)
		var col := Color(0.86, 0.82, 0.7) * (0.9 + 0.15 * _hash(h, k))
		_mesh_obox(st, p, Vector3(0.22, 0.004, 0.3), Basis(Vector3.UP, a), col)


# A fallen ceiling beam (with a chunk of plaster) across a corner, clear of
# the room's usual walking line.
func _beam(st: SurfaceTool, fy: float, seed: float) -> void:
	var r: Vector2 = ROOMS[int(seed * 4.0) % ROOMS.size()]
	var x := r.x + 1.7
	var z := r.y + 1.1
	var yaw := seed * TAU
	var b := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, deg_to_rad(4.0))
	_mesh_obox(st, Vector3(x, fy + 0.14, z), Vector3(2.2, 0.16, 0.16), b, Color(0.24, 0.17, 0.11))
	_mesh_obox(st, Vector3(x, fy + 0.06, z) + b * Vector3(0.6, 0.0, 0.3), Vector3(0.5, 0.1, 0.4), Basis(Vector3.UP, seed * 5.0), Color(0.55, 0.52, 0.46))


# An old portrait frame, askew, on the west partition wall in one ground
# floor room.
func _portraits() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in [0, 2]: # storeys 0 and 6 m
		var fy: float = float(i) * FH
		var x: float = 55.0 + float(i) * 1.3
		var y: float = fy + 1.7
		var z := -89.16
		var roll := deg_to_rad(6.0 - i * 4.0)
		var b := Basis(Vector3.FORWARD, roll)
		_mesh_obox(st, Vector3(x, y, z), Vector3(0.5, 0.62, 0.04), b, Color(0.2, 0.14, 0.09))
		_mesh_obox(st, Vector3(x, y, z + 0.03), Vector3(0.4, 0.5, 0.01), b, Color(0.32, 0.28, 0.22))
	_add_mesh("Portraits", st, _wood_mat("wood_old"))


# Cobwebs (alpha cards, unshaded) in every room's ceiling corners, and dust
# motes drifting in the light shafts.
func _cobwebs() -> void:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = Color(0.85, 0.85, 0.82, 0.35)
	mat.disable_receive_shadows = true
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 5:
		var fy := i * FH
		for r in ROOMS:
			for corner in [Vector2(-1.5, -1.2), Vector2(1.5, 1.2)]:
				var cx: float = r.x + corner.x
				var cz: float = r.y + corner.y
				var top := Vector3(cx, fy + FH - 0.05, cz)
				var a := top + Vector3(sign(corner.x) * -0.5, -0.35, 0.0)
				var b := top + Vector3(0.0, -0.35, sign(corner.y) * -0.5)
				st.set_color(Color(1, 1, 1, 1))
				st.add_vertex(top)
				st.set_color(Color(1, 1, 1, 0))
				st.add_vertex(a)
				st.add_vertex(b)
	var mi := _add_mesh("Cobwebs", st, mat)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


# Slow dust motes hanging in the day light shafts (game/life/Manor.gd
# _lights() draws the shafts themselves); toggled with them.
func _dust_motes() -> void:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.albedo_color = Color(1.0, 0.95, 0.8, 0.5)
	mat.disable_receive_shadows = true
	var quad := QuadMesh.new()
	quad.size = Vector2(0.02, 0.02)
	for i in 5:
		for wx in [57.0, 63.0]:
			var p := CPUParticles3D.new()
			p.name = "DustMotes_%d_%d" % [i, int(wx)]
			p.mesh = quad
			p.material_override = mat
			p.amount = 14
			p.lifetime = 6.0
			p.emitting = true
			p.local_coords = true
			p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
			p.emission_box_extents = Vector3(0.5, 0.5, 1.6)
			p.direction = Vector3(0.2, -1.0, 0.4)
			p.spread = 20.0
			p.gravity = Vector3.ZERO
			p.initial_velocity_min = 0.02
			p.initial_velocity_max = 0.08
			p.scale_amount_min = 0.6
			p.scale_amount_max = 1.4
			add_child(p)
			p.global_position = Vector3(wx - 0.2, i * FH + 1.0, -94.2)
			shafts.append({"mesh": p, "floor": i * FH})


func _static_body(n: String, layer: int) -> StaticBody3D:
	var b := StaticBody3D.new()
	b.name = n
	b.collision_layer = layer
	b.collision_mask = 0
	add_child(b)
	return b


func _box(b: CollisionObject3D, lo: Vector3, hi: Vector3) -> void:
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = hi - lo
	cs.shape = bs
	cs.position = (lo + hi) * 0.5
	b.add_child(cs)


func _obox(b: CollisionObject3D, centre: Vector3, size: Vector3, basis: Basis) -> void:
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	cs.transform = Transform3D(basis, centre)
	b.add_child(cs)


# --- floors and landings
func _floors() -> void:
	for i in range(1, 5):
		var y := i * FH
		_box(body, Vector3(52.0, y - 0.3, -95.8), Vector3(LAND_X.x, y, -82.2)) # the storey slab
	# the roof: south half and east strip
	_box(body, Vector3(52.0, ROOF_Y - 0.3, -95.8), Vector3(LAND_X.x, ROOF_Y, -89.2))
	_box(body, Vector3(61.0, ROOF_Y - 0.3, -89.2), Vector3(LAND_X.x, ROOF_Y, -82.2))
	# landings (and the ground floor under the stairwell)
	for y in [0.0, 3.0, 6.0, 9.0, 12.0]:
		_box(body, Vector3(LAND_X.x, y - 0.3, -95.8), Vector3(LAND_X.y, y, FLIGHT_S))
	for y in [0.0, 3.0, 6.0, 9.0, 12.0, ROOF_Y]:
		_box(body, Vector3(LAND_X.x, y - 0.3, FLIGHT_N), Vector3(LAND_X.y, y, -82.2))
	# the rooms' ground floor, level with the drawn floor
	_box(body, Vector3(52.0, -0.3, -95.8), Vector3(LAND_X.x, 0.0, -82.2))
	# the slot the export left between the top step and the north landing
	# slab (and between that slab and the north wall), drawn in
	var mat := _drawn_material("mesh_622")
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for y in [0.0, 3.0, 6.0, 9.0, 12.0, ROOF_Y]:
		_mesh_box(st, Vector3(LAND_X.x, y - 0.16, FLIGHT_N), Vector3(LAND_X.y, y, -84.24), Color.WHITE)
		_mesh_box(st, Vector3(LAND_X.x, y - 0.16, -82.96), Vector3(LAND_X.y, y, -82.34), Color.WHITE)
	_add_mesh("LandingFill", st, mat)


# --- stairs: one ramp per flight on RAMP_LAYER, the drawn treads on the ray-only layer
func _stairs() -> void:
	var faces := PackedVector3Array()
	var t := 0.3 # ramp thickness
	for b in WEST_BASES:
		var a := Vector3(0.0, b, FLIGHT_S - LEAD)
		var c := Vector3(0.0, b + FH, FLIGHT_N - LEAD)
		_ramp(WEST_LANE, a, c, t)
		_box(ramp_body, Vector3(WEST_LANE.x, b + FH - t, FLIGHT_N - LEAD), Vector3(WEST_LANE.y, b + FH, FLIGHT_N + 0.05))
		for k in range(1, STEPS + 1):
			_quad_faces(faces, WEST_LANE, FLIGHT_S + (k - 1) * RUN, FLIGHT_S + k * RUN, b + k * RISE)
	for b in EAST_BASES:
		var a := Vector3(0.0, b, FLIGHT_N + LEAD)
		var c := Vector3(0.0, b + FH, FLIGHT_S + LEAD)
		_ramp(EAST_LANE, a, c, t)
		_box(ramp_body, Vector3(EAST_LANE.x, b + FH - t, FLIGHT_S - 0.05), Vector3(EAST_LANE.y, b + FH, FLIGHT_S + LEAD))
		for s in STEPS:
			_quad_faces(faces, EAST_LANE, FLIGHT_S + s * RUN, FLIGHT_S + (s + 1) * RUN, b + FH - s * RISE)
	var cs := CollisionShape3D.new()
	var sh := ConcavePolygonShape3D.new()
	sh.backface_collision = true
	sh.set_faces(faces)
	cs.shape = sh
	cover_body.add_child(cs)


# A tilted box whose top face runs from a to c (y, z; x across `lane`).
func _ramp(lane: Vector2, a: Vector3, c: Vector3, t: float) -> void:
	var along := Vector3(0.0, c.y - a.y, c.z - a.z)
	var dir := along.normalized()
	var n := Vector3.RIGHT.cross(dir) # up for a ramp climbing north...
	if n.y < 0.0:
		n = -n # ...and for one climbing south
	var mid := Vector3((lane.x + lane.y) * 0.5, (a.y + c.y) * 0.5, (a.z + c.z) * 0.5)
	var basis := Basis(Vector3.RIGHT, n, Vector3.RIGHT.cross(n))
	_obox(ramp_body, mid - n * (t * 0.5), Vector3(lane.y - lane.x, t, along.length()), basis)


func _quad_faces(out: PackedVector3Array, lane: Vector2, z0: float, z1: float, y: float) -> void:
	var a := Vector3(lane.x, y, z0)
	var b := Vector3(lane.y, y, z0)
	var c := Vector3(lane.y, y, z1)
	var d := Vector3(lane.x, y, z1)
	out.append_array(PackedVector3Array([a, b, c, a, c, d]))


# --- railings where a landing ends over the open shaft (and round the shaft on the roof)
func _railings() -> void:
	var rails: Array = [] # [lo, hi]
	var h := 1.0
	for y in [3.0, 9.0]: # the south landing over the flight from the storey below
		rails.append([Vector3(WEST_LANE.x, y, FLIGHT_S - 0.08), Vector3(EAST_LANE.y, y + h, FLIGHT_S)])
	for y in [6.0, 12.0]: # the north landing over both lanes
		rails.append([Vector3(WEST_LANE.x, y, FLIGHT_N), Vector3(EAST_LANE.y, y + h, FLIGHT_N + 0.08)])
	# the roof: the east lane is open down to storey 4, the west lane is the last flight
	rails.append([Vector3(EAST_LANE.x - 0.1, ROOF_Y, FLIGHT_N), Vector3(EAST_LANE.y, ROOF_Y + h, FLIGHT_N + 0.08)])
	rails.append([Vector3(71.81, ROOF_Y, -95.7), Vector3(71.99, ROOF_Y + h, FLIGHT_N + 0.08)])
	rails.append([Vector3(69.45, ROOF_Y, -95.7), Vector3(69.9, ROOF_Y + h, FLIGHT_N)])
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for r in rails:
		var lo: Vector3 = r[0]
		var hi: Vector3 = r[1]
		_box(body, lo, hi)
		_balustrade(st, lo, hi)
	_add_mesh("Balustrades", st, _wood_mat("wood_old"))


# A worn wooden balustrade inside the rail box: a top rail, a mid rail and
# posts every ~0.5 m, a few of them missing.
func _balustrade(st: SurfaceTool, lo: Vector3, hi: Vector3) -> void:
	var along_x := (hi.x - lo.x) > (hi.z - lo.z)
	var cx := (lo.x + hi.x) * 0.5
	var cz := (lo.z + hi.z) * 0.5
	var len := (hi.x - lo.x) if along_x else (hi.z - lo.z)
	var a := lo.x if along_x else lo.z
	var col := Color(0.92, 0.86, 0.8)
	var rail := func(y0: float, y1: float, w: float) -> void:
		if along_x:
			_mesh_box(st, Vector3(lo.x, y0, cz - w), Vector3(hi.x, y1, cz + w), col)
		else:
			_mesh_box(st, Vector3(cx - w, y0, lo.z), Vector3(cx + w, y1, hi.z), col)
	rail.call(lo.y + 0.9, lo.y + 0.98, 0.045)
	rail.call(lo.y + 0.45, lo.y + 0.5, 0.03)
	var n := maxi(2, int(len / 0.5))
	for i in n + 1:
		var s := a + len * float(i) / float(n)
		if i > 0 and i < n and _hash(s, lo.y) < 0.18:
			continue # a lost post
		var tint := Color(1.0, 1.0, 1.0) * (0.85 + 0.2 * _hash(lo.y, s))
		if along_x:
			_mesh_box(st, Vector3(s - 0.035, lo.y, cz - 0.035), Vector3(s + 0.035, lo.y + 0.9, cz + 0.035), tint)
		else:
			_mesh_box(st, Vector3(cx - 0.035, lo.y, s - 0.035), Vector3(cx + 0.035, lo.y + 0.9, s + 0.035), tint)


# --- the headers over every doorway, on every storey (scene.json only has the ground floor's)
func _headers() -> void:
	for i in range(1, 5):
		for hd in HEADERS:
			_box(body, Vector3(hd[0] - 0.02, i * FH + 2.2, hd[1] - 0.02), Vector3(hd[2] + 0.02, i * FH + 3.0, hd[3] + 0.02))


# --- the pitched (butterfly) roof over the south half, the gables and the chimney
func _roof_pieces() -> void:
	for s in [[57.2, -94.2, 9.6, -1.0], [57.2, -90.8, 9.6, 1.0], [70.6, -94.2, 6.4, -1.0], [70.6, -90.8, 6.4, 1.0]]:
		_obox(body, Vector3(s[0], 16.75, s[1]), Vector3(s[2], 0.16, 4.6), Basis(Vector3.RIGHT, -s[3] * 0.55)) # an A-frame: low at the facades, the ridge at z -92.5
	for k in 4:
		var w := 7.4 - k * 2.15
		_box(body, Vector3(52.275, 15.7 + k * 0.72 - 0.39, -92.5 - w * 0.5), Vector3(52.725, 15.7 + k * 0.72 + 0.39, -92.5 + w * 0.5))
	for k in 2:
		var w := 3.4 - k * 1.6
		var z := -94.1 + k
		_box(body, Vector3(73.325, 15.7 + k * 0.68 - 0.36, z - w * 0.5), Vector3(73.775, 15.7 + k * 0.68 + 0.36, z + w * 0.5))
	_box(body, Vector3(69.8, 14.3, -95.9), Vector3(71.2, 16.5, -94.5))


# --- the rubble crates drawn in every room (mesh_649: twenty 12-triangle boxes)
func _crates() -> void:
	var mi := _drawn("mesh_649")
	if mi == null or mi.mesh == null:
		return
	var faces: PackedVector3Array = mi.global_transform * mi.mesh.get_faces()
	for k in range(0, faces.size() - 35, 36):
		var box := AABB(faces[k], Vector3.ZERO)
		for j in 36:
			box = box.expand(faces[k + j])
		if box.size.x < 1.2 and box.size.z < 1.2 and box.size.y > 0.3 and box.size.y < 0.9:
			_box(body, box.position, box.end)


# ------------------------------------------------------------ drawn edits

func _drawn(n: String) -> MeshInstance3D:
	var node: Node = game.scene_root.find_child(n, true, false)
	if node is MeshInstance3D:
		return node
	if node != null:
		for mi in node.find_children("", "MeshInstance3D", true, false):
			return mi
	return null


func _drawn_material(n: String) -> Material:
	var mi := _drawn(n)
	if mi == null or mi.mesh == null:
		return _wood_mat("stone_old")
	return mi.get_active_material(0)


# The rising-damp band (mesh_629) and its collider ran across the front
# doorway; the entrance faced the end of the west partition, and the east
# partition ran through the doorway joining the west and east rooms. Cut
# them, drawn and collided, on every storey.
func _cut_drawn() -> void:
	var names: Array = []
	for i in range(617, 652):
		names.append("mesh_%d" % i)
	# damp band on the west face: keep it either side of the doorway
	_cut_box(names, Vector3(51.9, -0.05, -96.25), Vector3(52.06, 1.45, -81.75), 2, [[-96.25, -89.9], [-88.5, -81.75]])
	_replace_collider(Vector2(51.98, -89.0), [[Vector3(51.9, 0.0, -96.2), Vector3(52.06, 1.4, -89.9)], [Vector3(51.9, 0.0, -88.5), Vector3(52.06, 1.4, -81.8)]])
	# west partition: starts 1.85 m in from the front wall (room for the
	# front door's leaves to swing in and a child to pass them)
	_cut_box(names, Vector3(52.29, -0.05, -89.36), Vector3(56.21, 15.05, -89.04), 0, [[54.2, 56.2]])
	_replace_collider(Vector2(54.25, -89.2), [[Vector3(54.2, 0.0, -89.35), Vector3(56.2, 15.0, -89.05)]])
	# east partition: open where it crossed the doorway in the x = 61 wall,
	# wide enough (2.2 m) for two children to pass round the wall's end
	_cut_box(names, Vector3(57.39, -0.05, -89.36), Vector3(65.01, 15.05, -89.04), 0, [[57.4, 59.9], [62.1, 65.0]])
	_replace_collider(Vector2(61.2, -89.2), [[Vector3(57.4, 0.0, -89.35), Vector3(59.9, 15.0, -89.05)], [Vector3(62.1, 0.0, -89.35), Vector3(65.0, 15.0, -89.05)]])


func _replace_collider(at: Vector2, boxes: Array) -> void:
	var col: Node = game.scene_root.get_node_or_null("Collision")
	if col != null:
		for b in col.get_children():
			if b is StaticBody3D and Vector2(b.position.x - at.x, b.position.z - at.y).length() < 0.05:
				col.remove_child(b)
				b.queue_free()
	for bx in boxes:
		_box(body, bx[0], bx[1])


# Every triangle of the named meshes lying wholly inside [lo, hi] (world)
# is replaced by one copy per keep range, its corners' world `axis`
# coordinate clamped into that range: an axis-aligned box drawn there is cut
# down to those spans (end faces move to the cut, the long faces shorten).
# Returns the number of triangles moved.
func _cut_box(names: Array, lo: Vector3, hi: Vector3, axis: int, keep: Array) -> int:
	var moved := 0
	var region := AABB(lo, hi - lo)
	for n in names:
		var mi := _drawn(n)
		if mi == null or not (mi.mesh is ArrayMesh):
			continue
		if not (mi.global_transform * mi.get_aabb()).intersects(region):
			continue
		var xf := mi.global_transform
		var inv := xf.affine_inverse()
		var mesh := mi.mesh as ArrayMesh
		var out := ArrayMesh.new()
		var changed := false
		for sfc in mesh.get_surface_count():
			var arrays := mesh.surface_get_arrays(sfc)
			var res := cut_arrays(arrays, xf, inv, region, axis, keep)
			if res > 0:
				changed = true
				moved += res
			out.add_surface_from_arrays(mesh.surface_get_primitive_type(sfc), arrays)
			out.surface_set_material(sfc, mesh.surface_get_material(sfc))
		if changed:
			mi.mesh = out
	return moved


# In place on one surface's arrays (see _cut_box). Returns triangles moved.
static func cut_arrays(arrays: Array, xf: Transform3D, inv: Transform3D, region: AABB, axis: int, keep: Array) -> int:
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var idx = arrays[Mesh.ARRAY_INDEX]
	if idx == null or (idx is PackedInt32Array and idx.is_empty()):
		idx = PackedInt32Array()
		for i in verts.size():
			idx.append(i)
	idx = PackedInt32Array(idx)
	var keep_idx := PackedInt32Array()
	var cut: Array = [] # triangles (3 vertex indices) to copy
	for t in idx.size() / 3:
		var inside := true
		for k in 3:
			if not region.has_point(xf * verts[idx[t * 3 + k]]):
				inside = false
				break
		if inside:
			cut.append([idx[t * 3], idx[t * 3 + 1], idx[t * 3 + 2]])
		else:
			keep_idx.append(idx[t * 3])
			keep_idx.append(idx[t * 3 + 1])
			keep_idx.append(idx[t * 3 + 2])
	if cut.is_empty():
		return 0
	# the per-vertex arrays, appended to for the copies
	var per_vertex := [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_TANGENT, Mesh.ARRAY_COLOR, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_TEX_UV2]
	var widths := {Mesh.ARRAY_TANGENT: 4}
	for rng in keep:
		for tri in cut:
			for vi in tri:
				var base := verts.size()
				for a in per_vertex:
					var arr = arrays[a]
					if arr == null:
						continue
					var w: int = widths.get(a, 1)
					if a == Mesh.ARRAY_VERTEX:
						var p: Vector3 = xf * verts[vi]
						p[axis] = clampf(p[axis], float(rng[0]), float(rng[1]))
						arr.append(inv * p)
					else:
						for j in w:
							arr.append(arr[vi * w + j])
					arrays[a] = arr
				verts = arrays[Mesh.ARRAY_VERTEX]
				keep_idx.append(base)
	arrays[Mesh.ARRAY_INDEX] = keep_idx
	return cut.size()


# ------------------------------------------------------------ doors

func _doors() -> void:
	var leaf_mat := _wood_mat("door")
	var iron_mat := _wood_mat("iron")
	for dw in DOORWAYS:
		var r: Array = dw.rect
		var along_z: bool = (r[3] - r[1]) > (r[2] - r[0]) # the opening runs along z (the front door) or x
		for fy in dw.floors:
			var centre := Vector3((r[0] + r[2]) * 0.5, fy, (r[1] + r[3]) * 0.5)
			var door := {"id": "%s_%d" % [dw.id, int(fy / FH)], "floor": fy, "centre": centre, "leaves": [], "open": false, "amount": 0.0, "sign": 1.0, "along_z": along_z}
			var span: float = (r[3] - r[1]) if along_z else (r[2] - r[0])
			var n: int = dw.leaves
			var w := (span - 0.04) / float(n)
			for li in n:
				var hinge: Vector3
				var dir: Vector3
				if along_z:
					# in the front wall, just inside its outer face
					var hx: float = r[0] + 0.25
					hinge = Vector3(hx, fy, r[1] + 0.02) if li == 0 else Vector3(hx, fy, r[3] - 0.02)
					dir = Vector3(0, 0, 1) if li == 0 else Vector3(0, 0, -1)
				else:
					hinge = Vector3(r[0] + 0.02, fy, centre.z) if li == 0 else Vector3(r[2] - 0.02, fy, centre.z)
					dir = Vector3(1, 0, 0) if li == 0 else Vector3(-1, 0, 0)
				door.leaves.append(_leaf(door.id + "_%d" % li, hinge, dir, w, leaf_mat, iron_mat, _hash(hinge.x + li, fy)))
			var audio := AudioStreamPlayer3D.new()
			audio.name = "Creak_" + door.id
			audio.unit_size = 4.0
			audio.max_distance = 30.0
			audio.volume_db = -4.0
			add_child(audio)
			audio.global_position = centre + Vector3(0, 1.4, 0)
			door.audio = audio
			# abandoned: some doors were left standing open
			if dw.id != "front" and _hash(centre.x, fy + 0.5) < 0.45:
				door.open = true
				door.amount = 1.0
				door.sign = 1.0 if _hash(fy, centre.x) < 0.5 else -1.0
			doors.append(door)
			_pose(door)
			for leaf in door.leaves:
				add_child(leaf.body)


# One hinged leaf: pivot at the hinge (floor level), the leaf along the
# pivot's +x. Returns {pivot, body, closed_yaw}.
func _leaf(n: String, hinge: Vector3, dir: Vector3, w: float, leaf_mat: Material, iron_mat: Material, seed: float) -> Dictionary:
	# the body itself is the pivot (moved directly each physics tick: a
	# synced AnimatableBody3D follows its own transform, not a parent's)
	var yaw := atan2(-dir.z, dir.x)
	var ab := AnimatableBody3D.new()
	ab.name = "Door_" + n
	ab.sync_to_physics = true
	ab.collision_layer = 1
	ab.collision_mask = 0
	# (added to the tree by _doors() once posed: a synced body takes its
	# first transform from the node as it enters, and after that only moves
	# from _physics_process; the manor node sits at the world origin)
	ab.transform = Transform3D(Basis(Vector3.UP, yaw), hinge)
	var pivot := ab
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(w, DOOR_H - 0.02, 0.07)
	cs.shape = bs
	cs.position = Vector3(w * 0.5, 0.02 + (DOOR_H - 0.02) * 0.5, 0.0)
	ab.add_child(cs)
	# the leaf: vertical boards, three ledges and two braces on the back,
	# strap hinges, a ring pull and a sagging, uneven bottom edge
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var boards := maxi(3, int(round(w / 0.15)))
	var bw := w / float(boards)
	for i in boards:
		var x0 := i * bw + 0.004
		var x1 := (i + 1) * bw - 0.004
		var sag := 0.02 + 0.05 * _hash(seed + i, 1.7)
		var top := DOOR_H - 0.02 * _hash(seed, i + 3.1)
		var tint := Color(1, 1, 1) * (0.78 + 0.3 * _hash(seed * 3.0 + i, 0.4))
		_mesh_box(st, Vector3(x0, sag, -0.022), Vector3(x1, top, 0.022), tint)
	var back := Color(0.8, 0.78, 0.76)
	for ly in [0.28, 1.06, 1.84]:
		_mesh_box(st, Vector3(0.05, ly - 0.07, -0.05), Vector3(w - 0.05, ly + 0.07, -0.022), back)
	for seg in [[0.28, 1.06], [1.06, 1.84]]:
		var a := Vector3(0.12, seg[0] + 0.06, -0.036)
		var b := Vector3(w - 0.12, seg[1] - 0.06, -0.036)
		var mid := (a + b) * 0.5
		var d := b - a
		var basis := Basis(Vector3.BACK, atan2(d.y, d.x))
		_mesh_obox(st, mid, Vector3(d.length(), 0.1, 0.028), basis, back)
	var ist := SurfaceTool.new()
	ist.begin(Mesh.PRIMITIVE_TRIANGLES)
	for hy in [0.34, 1.78]:
		_mesh_box(ist, Vector3(-0.01, hy - 0.03, 0.022), Vector3(w * 0.62, hy + 0.03, 0.03), Color.WHITE)
		_mesh_box(ist, Vector3(-0.03, hy - 0.06, -0.03), Vector3(0.015, hy + 0.06, 0.03), Color.WHITE)
	var rx := w - 0.12
	for k in 8: # the ring pull, a little octagon
		var a0 := TAU * k / 8.0
		var a1 := TAU * (k + 1) / 8.0
		var p0 := Vector3(rx + cos(a0) * 0.05, 1.0 + sin(a0) * 0.05, 0.04)
		var p1 := Vector3(rx + cos(a1) * 0.05, 1.0 + sin(a1) * 0.05, 0.04)
		var mid := (p0 + p1) * 0.5
		var d := p1 - p0
		_mesh_obox(ist, mid, Vector3(d.length() + 0.008, 0.012, 0.012), Basis(Vector3.BACK, atan2(d.y, d.x)), Color.WHITE)
	_mesh_box(ist, Vector3(rx - 0.03, 1.05, 0.022), Vector3(rx + 0.03, 1.1, 0.03), Color.WHITE)
	var mi := MeshInstance3D.new()
	mi.name = "Boards"
	st.generate_normals()
	mi.mesh = st.commit()
	mi.material_override = leaf_mat
	ab.add_child(mi)
	var im := MeshInstance3D.new()
	im.name = "Iron"
	ist.generate_normals()
	im.mesh = ist.commit()
	im.material_override = iron_mat
	ab.add_child(im)
	return {"pivot": pivot, "body": ab, "closed_yaw": yaw, "hinge": hinge}


func _pose(door: Dictionary) -> void:
	var ang := deg_to_rad(DOOR_OPEN_DEG) * _ease(float(door.amount)) * float(door.sign)
	var li := 0
	for leaf in door.leaves:
		# the second leaf of a pair hangs mirrored: it swings the other way round
		var s := 1.0 if li == 0 else -1.0
		var pv: Node3D = leaf.pivot
		pv.transform = Transform3D(Basis(Vector3.UP, float(leaf.closed_yaw) + ang * s), leaf.hinge)
		li += 1


static func _ease(t: float) -> float:
	return t * t * (3.0 - 2.0 * t)


# The door whose doorway is nearest p (flat, on p's storey) within reach, or {}.
func _nearest_door(p: Vector3) -> Dictionary:
	var best := {}
	var best_d := DOOR_REACH
	for d in doors:
		if absf(p.y - float(d.floor)) > 1.3:
			continue
		var c: Vector3 = d.centre
		var dist := Vector2(p.x - c.x, p.z - c.z).length()
		if dist < best_d:
			best_d = dist
			best = d
	return best


func nearest_dist(p: Vector3) -> float:
	var d := _nearest_door(p)
	if d.is_empty():
		return INF
	var c: Vector3 = d.centre
	return Vector2(p.x - c.x, p.z - c.z).length()


func prompt(p: Vector3) -> String:
	var d := _nearest_door(p)
	if d.is_empty():
		return ""
	return "E · Đóng cửa" if d.open else "E · Mở cửa"


func interact(p: Vector3) -> bool:
	var d := _nearest_door(p)
	if d.is_empty():
		return false
	toggle(d, p)
	return true


# Opens (away from `from`, so the leaf never swings into whoever pushed it)
# or closes a door, with its creak.
func toggle(d: Dictionary, from: Vector3) -> void:
	if not d.open:
		var c: Vector3 = d.centre
		# the leaves' closed normal: +x for a door in the partition... see _pose:
		# a positive swing moves the first leaf's free end to -n, n = its local +z
		var leaf: Dictionary = d.leaves[0]
		var yaw: float = leaf.closed_yaw
		var n := Vector3(sin(yaw), 0.0, cos(yaw))
		var side := (from - c).dot(n)
		d.sign = 1.0 if side >= 0.0 else -1.0
	d.open = not d.open
	var a: AudioStreamPlayer3D = d.audio
	if a != null:
		a.stream = _creak_open if d.open else _creak_close
		a.pitch_scale = 0.9 + 0.2 * _hash(float(d.floor), float(d.centre.x))
		a.play()
	if game != null and game.audio != null:
		game.audio.play_sfx("door_manor_creak", d.centre)


func door_by_id(id: String) -> Dictionary:
	for d in doors:
		if d.id == id:
			return d
	return {}


func _physics_process(delta: float) -> void:
	if game == null or game.player == null:
		return
	_t += delta
	var p: Vector3 = game.player.global_position
	_near = Vector2(p.x - MANOR_CENTRE.x, p.z - MANOR_CENTRE.z).length() < NEAR
	for d in doors:
		var target := 1.0 if d.open else 0.0
		if not is_equal_approx(float(d.amount), target):
			d.amount = move_toward(float(d.amount), target, delta / DOOR_TIME)
			_pose(d)
	_update_lights(p)
	_story_sync(delta)


# ------------------------------------------------------------ light

func _lights() -> void:
	var flame_mat := StandardMaterial3D.new()
	flame_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flame_mat.albedo_color = Color(1.0, 0.78, 0.4)
	flame_mat.emission_enabled = true
	flame_mat.emission = Color(1.0, 0.62, 0.25)
	flame_mat.emission_energy_multiplier = 4.0
	var wax := _wood_mat("wax")
	# candles: stubs on the floor by the walls and on the rubble, 2-3 a storey
	var spots := [[54.2, -94.6], [59.6, -87.6], [63.4, -94.9], [67.8, -83.6], [70.8, -95.1]]
	for i in 5:
		var fy := i * FH
		for k in 3:
			var s: Array = spots[(i * 2 + k) % spots.size()]
			var pos := Vector3(float(s[0]) + (_hash(i, k) - 0.5) * 0.6, fy, float(s[1]) + (_hash(k, i) - 0.5) * 0.4)
			_candle(pos, flame_mat, wax, k == 0)
	# daylight leaking in round the boarded windows: a soft cool fill in each room, by day
	for i in 5:
		for room in [[56.6, -92.4], [65.3, -92.4], [56.6, -85.8], [65.3, -85.8], [71.8, -91.5], [71.8, -86.5]]:
			var l := OmniLight3D.new()
			l.name = "WindowLeak"
			l.light_color = Color(0.84, 0.88, 1.0)
			l.omni_range = 8.5
			l.omni_attenuation = 1.0
			l.shadow_enabled = false
			l.light_energy = 0.0
			add_child(l)
			l.global_position = Vector3(float(room[0]), i * FH + 2.3, float(room[1]))
			leaks.append({"light": l, "floor": i * FH})
	# light shafts through the boarded south windows (x 57 and 63), by day
	var shaft_mat := StandardMaterial3D.new()
	shaft_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	shaft_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	shaft_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	shaft_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	shaft_mat.albedo_color = Color(1.0, 0.9, 0.7, 0.16)
	shaft_mat.vertex_color_use_as_albedo = true
	shaft_mat.disable_receive_shadows = true
	for i in 5:
		for wx in [57.0, 63.0]:
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			var y := i * FH + 1.65
			# a slanting slab of light from the window down onto the floor
			for slat in 3:
				var zx: float = wx - 0.35 + slat * 0.35
				var top := Vector3(zx, y + 0.45, -95.62)
				var bot := Vector3(zx + 0.25, i * FH + 0.02, -93.2 - slat * 0.2)
				_shaft_quad(st, top, bot, 0.16)
			var mi := MeshInstance3D.new()
			mi.name = "LightShaft_%d_%d" % [i, int(wx)]
			mi.mesh = st.commit()
			mi.material_override = shaft_mat
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(mi)
			shafts.append({"mesh": mi, "floor": i * FH})


# A slanting ribbon of light from the window (top) to the floor (bot): alpha
# falls off to nothing at its edges and toward the floor, so it reads as
# dusty air, not a board.
func _shaft_quad(st: SurfaceTool, top: Vector3, bot: Vector3, w: float) -> void:
	var side := Vector3(w, 0, 0)
	var mid_t := top
	var mid_b := bot
	var clear := Color(1, 1, 1, 0)
	var lit := Color(1, 1, 1, 1)
	var dim := Color(1, 1, 1, 0.25)
	for s in [-1.0, 1.0]:
		var et: Vector3 = top + side * s
		var eb: Vector3 = bot + side * 1.6 * s
		for v in [[mid_t, lit], [et, clear], [eb, clear], [mid_t, lit], [eb, clear], [mid_b, dim]]:
			st.set_color(v[1])
			st.add_vertex(v[0])


func _candle(pos: Vector3, flame_mat: Material, wax: Material, main: bool) -> void:
	var root := Node3D.new()
	root.name = "Candle"
	add_child(root)
	root.global_position = pos
	var h := 0.08 + 0.1 * _hash(pos.x, pos.z)
	var stub := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.025
	cm.bottom_radius = 0.03
	cm.height = h
	cm.radial_segments = 8
	stub.mesh = cm
	stub.material_override = wax
	stub.position.y = h * 0.5
	root.add_child(stub)
	var flame := MeshInstance3D.new()
	var fm := SphereMesh.new()
	fm.radius = 0.014
	fm.height = 0.05
	fm.radial_segments = 6
	fm.rings = 3
	flame.mesh = fm
	flame.material_override = flame_mat
	flame.position.y = h + 0.03
	flame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(flame)
	var l := OmniLight3D.new()
	l.light_color = Color(1.0, 0.7, 0.4)
	l.omni_range = 5.5 if main else 4.0
	l.omni_attenuation = 1.4
	l.shadow_enabled = false
	l.light_energy = 0.0
	l.position.y = h + 0.12
	root.add_child(l)
	lights.append({"light": l, "flame": flame, "floor": pos.y, "phase": _hash(pos.x, pos.z) * 20.0, "main": main})


func _update_lights(p: Vector3) -> void:
	var here := storey(p.y)
	var night: bool = game.night if "night" in game else false
	for e in lights:
		var l: OmniLight3D = e.light
		var fl: int = storey(float(e.floor))
		var on: bool = _near and absi(fl - here) <= 1 and (not night or e.main)
		(e.flame as Node3D).visible = _near and (not night or e.main)
		l.visible = on
		if not on:
			continue
		var ph: float = e.phase
		var flicker := 0.8 + 0.12 * sin(_t * 9.1 + ph) + 0.08 * sin(_t * 23.7 + ph * 1.7) + 0.06 * sin(_t * 3.3 + ph * 0.5)
		if night:
			l.light_color = Color(0.62, 0.72, 1.0) # a cold, ghostly flame
			l.light_energy = 0.28 * flicker
		else:
			l.light_color = Color(1.0, 0.7, 0.4)
			l.light_energy = (1.3 if e.main else 0.8) * flicker
	for s in shafts:
		(s.mesh as Node3D).visible = _near and not night and absi(storey(float(s.floor)) - here) <= 1
	for e in leaks:
		var lk: OmniLight3D = e.light
		lk.visible = _near and not night and absi(storey(float(e.floor)) - here) <= 1
		lk.light_energy = 1.6 if lk.visible else 0.0


# ------------------------------------------------------------ sound

# A door's creak: a stick-slip train of clicks whose rate glides up and back
# down (the hinge catching and letting go), each click ringing the wooden
# leaf's low resonances; `thud` ends it with the leaf knocking the frame.
static func make_creak(length: float, thud: bool, rate := 22050) -> AudioStreamWAV:
	var n := int(length * rate)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1991 if thud else 1990
	var t_next := 0.0
	var res := [[620.0, 0.0, 0.0], [1450.0, 0.0, 0.0], [2900.0, 0.0, 0.0]] # f, y1, y2 (two-pole resonators)
	var coefs := []
	for r in res:
		var f: float = r[0]
		var q := 0.992
		coefs.append([2.0 * q * cos(TAU * f / rate), -q * q])
	var gains := [0.5, 0.35, 0.15]
	var body_len := length - (0.22 if thud else 0.0)
	for i in n:
		var t := float(i) / rate
		var x := 0.0
		if t < body_len and t >= t_next:
			var u := t / body_len
			var hz := 70.0 + 260.0 * sin(PI * pow(u, 0.8)) + 60.0 * sin(u * 23.0)
			x = (0.6 + 0.4 * rng.randf()) * (1.0 - 0.6 * u)
			t_next = t + (1.0 / hz) * (0.85 + 0.3 * rng.randf())
		var y := 0.0
		for k in res.size():
			var r: Array = res[k]
			var c: Array = coefs[k]
			var yk: float = x + float(c[0]) * float(r[1]) + float(c[1]) * float(r[2])
			r[2] = r[1]
			r[1] = yk
			y += yk * float(gains[k])
		if thud and t >= body_len:
			var tt := t - body_len
			y += 0.9 * sin(TAU * 95.0 * tt) * exp(-tt * 28.0) + 0.3 * (rng.randf() - 0.5) * exp(-tt * 60.0)
		var env := minf(1.0, t / 0.02) * minf(1.0, (length - t) / 0.05)
		buf[i] = y * env
	var peak := 0.001
	for v in buf:
		peak = maxf(peak, absf(v))
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in n:
		var s := int(clampf(buf[i] / peak * 0.8, -1.0, 1.0) * 32000.0)
		data.encode_s16(i * 2, s)
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.stereo = false
	w.data = data
	return w


# ------------------------------------------------------------ mesh helpers

func _wood_mat(key: String) -> Material:
	if _mats.has(key):
		return _mats[key]
	var p := {}
	match key:
		"door": p = {"base": Color(0.24, 0.17, 0.11), "top": R.WOOD, "side": R.WOOD, "tint": 0.85, "rough": 0.95, "normal": 1.3}
		"wood_old": p = {"base": Color(0.22, 0.16, 0.1), "top": R.WOOD, "side": R.WOOD, "tint": 0.85, "rough": 0.95, "normal": 1.2}
		"iron": p = {"base": Color(0.16, 0.13, 0.11), "top": R.METAL, "side": R.METAL, "tint": 1.0, "metal": 0.5, "rough": 0.8}
		"wax": p = {"base": Color(0.86, 0.82, 0.7), "top": R.PAINT, "side": R.PAINT, "tint": 1.0, "rough": 0.6}
		"tile_floor": p = {"base": Color(0.55, 0.5, 0.42), "top": R.CONCRETE, "side": R.CONCRETE, "tint": 0.85, "vertex": true, "rough": 0.85, "grime": 0.5, "tile": 2.4}
		"brick": p = {"base": Color(0.45, 0.24, 0.18), "top": R.BRICK, "side": R.BRICK, "tint": 0.9, "vertex": true, "rough": 0.9}
		"wall_patch": p = {"base": Color(0.7, 0.68, 0.6), "top": R.PLASTER, "side": R.PLASTER, "tint": 0.85, "vertex": true, "grime": 0.6}
		"paper": p = {"base": Color(0.85, 0.82, 0.72), "top": R.FABRIC, "side": R.FABRIC, "tint": 0.95, "vertex": true, "rough": 0.7}
		_: p = {"base": Color(0.37, 0.35, 0.3), "top": R.ROCK, "side": R.ROCK, "tint": 0.6}
	var m: Material
	var rl = game.realism if game != null and "realism" in game else null
	if rl != null and rl.albedo_layers != null:
		m = rl._surface(p)
	else:
		var sm := StandardMaterial3D.new()
		sm.albedo_color = p.get("base", Color(0.5, 0.5, 0.5))
		sm.vertex_color_use_as_albedo = p.get("vertex", false)
		sm.roughness = p.get("rough", 0.9)
		m = sm
	_mats[key] = m
	return m


func _add_mesh(n: String, st: SurfaceTool, mat: Material) -> MeshInstance3D:
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.name = n
	mi.mesh = st.commit()
	mi.material_override = mat
	add_child(mi)
	return mi


func _mesh_box(st: SurfaceTool, lo: Vector3, hi: Vector3, col: Color) -> void:
	_mesh_obox(st, (lo + hi) * 0.5, hi - lo, Basis(), col)


func _mesh_obox(st: SurfaceTool, c: Vector3, s: Vector3, b: Basis, col: Color) -> void:
	st.set_smooth_group(-1)
	st.set_color(col)
	var ax := b.x * (s.x * 0.5)
	var ay := b.y * (s.y * 0.5)
	var az := b.z * (s.z * 0.5)
	for f in [[ax, ay, az], [-ax, ay, az], [ay, az, ax], [-ay, az, ax], [az, ax, ay], [-az, ax, ay]]:
		var n: Vector3 = f[0]
		var u: Vector3 = f[1]
		var v: Vector3 = f[2]
		var q := [c + n - u - v, c + n + u - v, c + n + u + v, c + n - u + v]
		_tri(st, q[0], q[1], q[2], n)
		_tri(st, q[0], q[2], q[3], n)


static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, outward: Vector3) -> void:
	if (a - c).cross(a - b).dot(outward) < 0.0:
		var t := b
		b = c
		c = t
	st.add_vertex(a)
	st.add_vertex(b)
	st.add_vertex(c)


static func _hash(a: float, b: float) -> float:
	var n := sin(a * 12.9898 + b * 78.233) * 43758.5453
	return n - floorf(n)
