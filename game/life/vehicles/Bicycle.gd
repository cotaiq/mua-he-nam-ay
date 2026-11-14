extends Node3D
# game/life/Bicycle.gd — the player's own "xe đạp Phượng Hoàng" (wave 4
# Task 1): a procedural 1991 roadster sized for a child, parked in the Nhà em
# yard, and its ride controller.
#
# Mesh: a black enamel diamond frame with gold bands, a chromed rear rack,
# mudguards, 22-inch spoked wheels, a chain ring, cranks with pedals that
# stay level, swept-back roadster bars with grips, a sprung leather saddle
# and a side stand. Separate nodes turn: both wheels (v / r), the crank (the
# pedal cadence) and the fork with the bars (the steering).
#
# Riding (E near the bike mounts, E again stops and gets off): W pedals, S
# brakes, Space brakes hard, A/D steer, Shift stands on the pedals (a sprint
# that costs stamina). S held at a stop walks the bike back (both feet on the
# ground, small steps); stopped, the rider puts a foot down and the bike
# tilts onto it (foot_down), so a bike at rest never balances on its own. BikeRules does the physics; the player's own
# CharacterBody3D (plus a long capsule along the bike while riding) moves
# and collides, the frame follows the ground under both wheels (raycasts)
# and pitches to the slope, and leans into turns. Off the footpath on steep
# mountain ground or into a wall the bike only slows (it used to throw the rider:
# "Ngã xe!"). BikePose (a SkeletonModifier3D) poses the rider every frame.
#
# SceneRebuilder's hooks are its _bike_* functions.

const BikeRules = preload("res://game/life/vehicles/BikeRules.gd")
const BikePose = preload("res://game/life/vehicles/BikePose.gd")
const DataStore = preload("res://game/core/DataStore.gd")
const Places = preload("res://game/Places.gd")
const MeshyFit = preload("res://game/world/MeshyFit.gd")
const MESHY := "bicycle" # assets/meshy/vehicles/bicycle.glb, fitted by assets/meshy/fit.json

enum State { PARKED, MOUNTING, RIDING, DISMOUNTING, FALLEN }

const MOUNT_TIME := 0.45
const DISMOUNT_TIME := 0.4
const MOUNT_RANGE := 1.5
const PARK_LEAN := deg_to_rad(7.0) # on its side stand
const FALL_LEAN := deg_to_rad(74.0)
const STEER_AXIS_TILT := deg_to_rad(20.0) # head angle 70°
const STEER_BASE := Vector3(0.0, 0.28, 0.41) # a point on the steering axis
const GRIP_X := 0.205
const LEFT_STEP := 0.6 # the rider stands this far to the bike's left
# A foot down at a stop: the bike tilts onto the planted side, the hips slide
# off the saddle toward it (a child's leg can't reach the ground from the
# saddle) and the foot stands on the ground beside the pedals.
const FOOT_TILT := deg_to_rad(8.0)
const FOOT_DOWN_SPEED := 0.3 # m/s: slower than this (and not pedalling) a foot goes down
const FOOT_DOWN_RATE := 4.0 # 1/s blend
const FOOT_OUT := 0.29 # the planted ball of the foot from the frame's mid-plane, m
const FOOT_Z := -0.14 # ... and along the bike (the hips are at -0.25)
const HIP_SLIDE := Vector3(0.08, -0.12, -0.09) # hips toward the planted side (x flips)
# walking it back: astride the top tube, on tiptoe, small steps
const CAM_HOLD := 2.5 # s the camera stays where the player put it
const CAM_FOLLOW := 0.7 # 1/s: how fast it drifts behind a bike rolling at 4 m/s or more
const WALK_OUT := 0.2
const WALK_HIP := Vector3(0.0, -0.12, 0.07)
const WALK_STRIDE := 0.32 # m of travel per step cycle of one foot
const WALK_LIFT := 0.06
const SOLE_GROUND := 0.017 # the ball joint above the sole (FootIK's sole lift)

var game
var state: int = State.PARKED
var speed := 0.0 # m/s along the ground
var heading := 0.0 # yaw: forward = (sin, 0, cos)
var steer := 0.0 # fork angle, + = left
var lean := PARK_LEAN # + = leaning to the left
var pitch := 0.0 # + = nose up
var crank := PI * 0.5 # right crank angle, 0 = up, turning forward
var wheel_angle := 0.0
var stand := 0.0 # 0 seated .. 1 standing on the pedals
var rock := 0.0
var pedalling := false
var sprinting := false
var foot_down := 0.0 # 0 riding .. 1 a foot planted at a stop
var foot_side := 1.0 # the planted foot: +1 left, -1 right
var walk := 0.0 # 0 .. 1 walking the bike back (both feet down)
var walk_dist := 0.0 # metres walked back (phases the steps)
var input_override := {} # test hook: {throttle, steer, brake, hard, sprint}
var last_fall := "" # "", "wall" or "slope" (VerifyGame / captures)
var fall_count := 0

var _t := 0.0 # state timer
var _visual_from := Transform3D.IDENTITY
var _stop_then_off := false
var _wheel_spin := 0.0 # rad/s after a fall
var _was_braking := false # bike_brake sfx: only fires on the rising edge
var _lean_from := 0.0
var _ground_y := 0.0
var _cam_set := 0.0 # cam_yaw as this script last left it (a different value = the player looked round)
var _cam_hold := 0.0 # s left before the camera may drift behind the bike again

var frame: Node3D
var rear_wheel: Node3D
var front_wheel: Node3D
var steer_pivot: Node3D
var steer_node: Node3D
var crank_node: Node3D
var pedal_l: Node3D
var pedal_r: Node3D
var grip_l: Node3D
var grip_r: Node3D
var kickstand: Node3D
var modifier = null # BikePose
var _skel: Skeleton3D = null
var _ride_shape: CollisionShape3D = null
var body: StaticBody3D = null # parked / fallen: the player can't walk through it
var _body_shape: CollisionShape3D = null
var _mats := {}
# The bike's own measures (frame metres): the axles' z, the wheel radius, the
# hips' seat. The Meshy roadster (scaled to a child's 18-inch bike) brings its
# own; the drawn-in-code one uses BikePose's.
var geo := {"rear_z": BikePose.REAR_AXLE.z, "front_z": BikePose.FRONT_AXLE.z, "wheel_r": BikePose.WHEEL_R, "hip_seat": BikePose.HIP_SEAT, "meshy": false}


func setup(g) -> void:
	game = g
	name = "Bicycle"
	_build()
	if game != null and game.combat != null and game.combat.has_signal("fainted"):
		game.combat.fainted.connect(func(): if riding_or_mounting(): dismount(true))


# --- state -------------------------------------------------------------------

func riding() -> bool:
	return state == State.RIDING


func is_fallen() -> bool:
	return state == State.FALLEN


func riding_or_mounting() -> bool:
	return state == State.MOUNTING or state == State.RIDING or state == State.DISMOUNTING


# The rider pose's weight (BikePose influence): the mount/dismount blend.
func pose_weight() -> float:
	match state:
		State.MOUNTING:
			return _smooth(_t / MOUNT_TIME)
		State.RIDING:
			return 1.0
		State.DISMOUNTING:
			return 1.0 - _smooth(_t / DISMOUNT_TIME)
	return 0.0


func near(p: Vector3) -> bool:
	var d := Vector2(p.x - global_position.x, p.z - global_position.z)
	return d.length() < MOUNT_RANGE


# Parks the bike at `p` facing `yaw` (on its stand).
func place(p: Vector3, yaw: float) -> void:
	if riding_or_mounting() or _ride_shape != null:
		_release_rider() # moved out from under a rider: nobody stays posed on it
	state = State.PARKED
	speed = 0.0
	heading = yaw
	steer = deg_to_rad(12.0)
	lean = PARK_LEAN
	pitch = 0.0
	_ground_y = p.y
	_set_pos(p)
	rotation = Vector3(0.0, heading, 0.0)
	_follow_ground(true)
	_apply_visuals()
	_set_solid(true)


# --- never lost (plan 3, Q7) -----------------------------------------------------

const LOST_DIST := 400.0 # m from home on the ground plane
const HOME_NEAR := 15.0 # m from the yard spot: "ngay trong sân nhà"
const FALL_NEAR := 60.0 # m from the foot of the fall: "gần chỗ nước chảy mạnh"
const PLACE_NEAR := 30.0 # m: a named place this close beats a stream beside the bike
const PLACE_FAR := 200.0 # m: farther than this from every named place, "xa làng lắm"
const STREAM_NEAR := 10.0 # m from a water cell
const DECK_CLEAR := 0.35 # m above the bed / sea level: higher than that is a deck or a bank, not water
const PLAYER_NEAR := 150.0 # m: a bike this close to the player is not "left behind"
const MORNING_LINE := "Mẹ nói: Chú công an mang xe đạp của con về sân nhà rồi đấy."
# What ông trưởng thôn calls the places of assets/places.json (no place is named by a coordinate).
const PLACE_LABELS := {"bee_tree": "cây ong", "hen_yard": "sân nuôi gà", "rooster": "chuồng gà",
	"cho": "chợ làng", "bo_suoi": "bờ suối", "bai_rac": "bãi rác"}
const GIVER_LABELS := {"bang_tin": "bảng tin", "truong_thon": "nhà trưởng thôn", "cong_an": "đồn công an",
	"thu_y": "trạm thú y", "kiem_lam": "trạm kiểm lâm", "buu_dien": "bưu điện", "nha_van_hoa": "nhà văn hóa"}


func _pos() -> Vector3:
	return global_position if is_inside_tree() else position


func _set_pos(p: Vector3) -> void:
	if is_inside_tree():
		global_position = p
	else:
		position = p # unit tests build a bike outside the tree


func _home_point() -> Vector3:
	var h = game.get("home") if game != null else null
	if h != null and h.has_method("bike_point"):
		return h.bike_point()
	return Vector3.INF


# Water only counts where the bike stands in it: a bike on a footbridge or a plank
# over a canal (its y is the deck, above the bed) or on dry sand at a beach edge
# (above the sea level) is not in water.
func _in_water(x: float, z: float, y := -INF) -> bool:
	var vd = game.get("valley_dressing") if game != null else null
	if vd != null and vd.has_method("is_water") and vd.is_water(x, z):
		if y == -INF or not (game != null and game.has_method("_terrain_height")):
			return true
		if y <= float(game._terrain_height(x, z)) + DECK_CLEAR:
			return true
	var oc = game.get("world_ocean") if game != null else null
	if oc != null and oc.has_method("is_sea") and oc.is_sea(x, z):
		if y != -INF and oc.get("sea_level") != null and y > float(oc.sea_level) + DECK_CLEAR:
			return false
		return true
	return false


# Too far from home (400 m on the ground plane) or in water: it would never be found.
func lost() -> bool:
	var home := _home_point()
	if home == Vector3.INF:
		return false
	var p := _pos()
	if Vector2(p.x - home.x, p.z - home.z).length() > LOST_DIST:
		return true
	return _in_water(p.x, p.z, p.y)


# Parks the bike back in the yard at home (not under a rider).
func bring_home() -> void:
	if riding_or_mounting():
		return
	var home := _home_point()
	if home == Vector3.INF:
		return
	var h = game.get("home")
	place(home, float(h.bike_yaw()) if h.has_method("bike_yaw") else 0.0)


# The player stands within PLAYER_NEAR of the bike (a save made while riding, or
# a bike parked in the city or on the mountain, comes back to the child, not home).
func _player_near() -> bool:
	var pl = game.get("player") if game != null else null
	if pl == null or not (pl is Node3D):
		return false
	var pp: Vector3 = pl.global_position if pl.is_inside_tree() else pl.position
	var p := _pos()
	return Vector2(pp.x - p.x, pp.z - p.z).length() <= PLAYER_NEAR


# new_day: a lost bike nobody rides is brought home in the night; Mẹ says so.
# True when it was brought.
func on_new_day() -> bool:
	if riding_or_mounting() or not lost() or _player_near():
		return false
	bring_home()
	if game != null and game.has_method("_toast"):
		game._toast(MORNING_LINE) # not priority: the new-day toasts that follow queue it up instead of hiding it
	return true


# Roughly where the bike is, in words (no coordinates): what ông trưởng thôn says.
func where_hint() -> String:
	var p := _pos()
	var home := _home_point()
	if home != Vector3.INF and Vector2(p.x - home.x, p.z - home.z).length() < HOME_NEAR:
		return "ngay trong sân nhà"
	var town = game.get("world_town") if game != null else null
	if town != null and bool(town.plan_ready) and town.plan != null and (town.plan.rect as Rect2).has_point(Vector2(p.x, p.z)):
		return "ngoài phố"
	var vd = game.get("valley_dressing") if game != null else null
	if vd != null and vd.fall_base != Vector3.INF and Vector2(p.x - vd.fall_base.x, p.z - vd.fall_base.z).length() < FALL_NEAR:
		return "gần chỗ nước chảy mạnh"
	var near_place := _nearest_place(Vector2(p.x, p.z))
	if near_place.name != "" and near_place.dist < PLACE_NEAR:
		return "gần " + str(near_place.name)
	if vd != null and vd.has_method("water_near") and vd.water_near(p.x, p.z, STREAM_NEAR):
		return "gần chỗ nước chảy mạnh"
	if near_place.name == "":
		return ""
	return "xa làng lắm" if float(near_place.dist) > PLACE_FAR else "gần " + str(near_place.name)


# {name, dist} of the nearest named place of givers.json / places.json.
static func _nearest_place(at: Vector2) -> Dictionary:
	var best := {"name": "", "dist": INF}
	var givers = DataStore.table("givers").get("givers", [])
	if givers is Array:
		for g in givers:
			if not (g is Dictionary) or not GIVER_LABELS.has(str(g.get("id", ""))) or not (g.get("pos") is Array):
				continue
			var q: Array = g.pos
			var d := at.distance_to(Vector2(float(q[0]), float(q[2])))
			if d < float(best.dist):
				best = {"name": GIVER_LABELS[str(g.id)], "dist": d}
	for id in PLACE_LABELS:
		var c := Places.xz(id)
		var d := at.distance_to(c)
		if d < float(best.dist):
			best = {"name": PLACE_LABELS[id], "dist": d}
	return best


# --- mount / dismount ----------------------------------------------------------

func can_mount() -> bool:
	if game == null or game.player == null or riding_or_mounting():
		return false
	if game.stats != null and game.stats.dead:
		return false
	if game.movement_locked or game.flying or not game.climbing.is_empty() or not game.activity.is_empty():
		return false
	if game.fishing != null and game.fishing.active():
		return false
	if game.kame_charge > 0.0 or game.kame_beam_left > 0.0 or game.roll_left > 0.0:
		return false
	return near(game.player.global_position)


# Test hook and the E action: climbs on (a short pose blend).
func mount() -> bool:
	if game == null or game.player == null or riding_or_mounting():
		return false
	if not _ensure_rig():
		return false
	if game.archery != null and game.archery.state != 0:
		game.archery.cancel()
	state = State.MOUNTING
	_set_solid(false)
	_t = 0.0
	speed = 0.0
	if game.audio != null:
		game.audio.play_sfx("bike_bell", self)
	_stop_then_off = false
	_lean_from = lean
	# the child climbs on with the left foot still on the ground
	foot_down = 1.0
	foot_side = 1.0
	walk = 0.0
	last_fall = ""
	_visual_from = game.player_visual.global_transform if game.player_visual != null else global_transform
	# the rider's body moves onto the bike; the model blends across
	game.player.global_position = Vector3(global_position.x, maxf(global_position.y, _ground_y) + 0.05, global_position.z)
	game.player.velocity = Vector3.ZERO
	game.heading_angle = heading
	game.notify_teleport()
	_set_hand_visible(false)
	_add_ride_shape()
	modifier.active = true
	return true


# Test hook: gets off now (the bike stays where it is, on its stand).
# instant skips the step-off blend (a faint).
func dismount(instant := false) -> void:
	if not riding_or_mounting():
		return
	if instant:
		_finish_dismount()
		return
	state = State.DISMOUNTING
	_t = 0.0
	_visual_from = frame.global_transform


# E while riding: brake to a stop, then step off.
func request_dismount() -> void:
	if state == State.RIDING:
		if speed < 1.2:
			dismount()
		else:
			_stop_then_off = true
	elif state == State.MOUNTING:
		dismount(true)


func _finish_dismount() -> void:
	var fell := state == State.FALLEN
	if not fell:
		state = State.PARKED
		speed = 0.0
		if game != null and game.audio != null:
			game.audio.play_sfx("bike_kickstand", self)
	if game != null and game.audio != null:
		game.audio.stop_loop("bike_chain")
		game.audio.stop_loop("bike_freewheel")
	_stop_then_off = false
	stand = 0.0
	rock = 0.0
	if modifier != null:
		modifier.active = false
		modifier.influence = 0.0
	_remove_ride_shape()
	_set_hand_visible(true)
	if game == null or game.player == null:
		return
	game.player.global_position = beside_spot(fell)
	game.player.velocity = Vector3.ZERO
	game.heading_angle = heading
	game.notify_teleport()
	if game.player_visual != null:
		game.player_visual.transform = Transform3D(Basis(Vector3.UP, heading).scaled(Vector3.ONE * 0.94), Vector3.ZERO)
	game.last_safe_pos = game.player.global_position
	_apply_visuals()
	_set_solid(true)


# Where the rider stands after stepping off: on the bike's left, or its
# right when that is blocked (a thrown rider lands on the right, the bike
# tips over to its left). Also used by SaveGame for a save taken riding.
func beside_spot(fell := false) -> Vector3:
	var left := global_basis.x * (-1.0 if fell else 1.0)
	var spot := global_position + left * LEFT_STEP
	if _blocked(global_position, spot):
		spot = global_position - left * LEFT_STEP
		if _blocked(global_position, spot):
			spot = global_position
	return Vector3(spot.x, maxf(game._ground_height(spot.x, spot.z, spot.y + 0.5), spot.y) + 0.05, spot.z)


func _fall(reason: String) -> void:
	last_fall = reason
	fall_count += 1
	var hit_speed := speed
	state = State.FALLEN
	_t = 0.0
	_lean_from = lean
	_wheel_spin = BikeRules.wheel_rate(hit_speed)
	speed = 0.0
	if game != null and game.audio != null:
		game.audio.play_sfx("bike_crash", self)
	_finish_dismount()
	if game == null:
		return
	if game.player_skills != null:
		game.player_skills.play_clip("Hit_Knockback", 0.9)
	if game.stats != null:
		game.stats.take_damage(clampf(4.0 + hit_speed * 0.8, 4.0, 14.0))
	game.cam_shake = maxf(game.cam_shake, 0.35)
	game._toast("Ngã xe!", true)


# --- per frame -----------------------------------------------------------------

# Called from SceneRebuilder._update_player while the bike owns the player.
# Returns false when the bike isn't carrying the player this tick.
func drive(delta: float) -> bool:
	if not riding_or_mounting():
		return false
	if game.stats != null and game.stats.dead:
		dismount(true)
		return false
	_t += delta
	if game.realism != null:
		game.realism.animate(game.player_rig, "Idle")
	match state:
		State.MOUNTING:
			lean = lerpf(_lean_from, FOOT_TILT * foot_side, _smooth(_t / MOUNT_TIME))
			steer = move_toward(steer, 0.0, delta * 1.5)
			_move(delta, 0.0, 0.0, true, false, 0.0)
			if _t >= MOUNT_TIME:
				state = State.RIDING
				_t = 0.0
		State.RIDING:
			var inp := _read_input()
			var throttle: float = inp.throttle
			var brake: float = inp.brake
			var hard: bool = inp.hard
			var back: bool = inp.back
			if _stop_then_off:
				throttle = 0.0
				hard = true
				back = false
				if speed < 0.3:
					dismount()
			var want_sprint: bool = inp.sprint and throttle > 0.05
			sprinting = want_sprint and (game.player_skills == null or game.player_skills.sprint_ok(delta, true))
			_move(delta, throttle, brake, hard, sprinting, float(inp.steer), back)
		State.DISMOUNTING:
			_move(delta, 0.0, 1.0, true, false, 0.0)
			lean = move_toward(lean, PARK_LEAN, delta * 0.6)
			if _t >= DISMOUNT_TIME:
				_finish_dismount()
				return true
	if state == State.PARKED or state == State.FALLEN:
		return true # a fall this tick: the game takes the player back next tick
	_place_rider(delta)
	return true


func _physics_process(delta: float) -> void:
	# parked or lying after a fall: settle, spin the wheels down
	if riding_or_mounting():
		return
	_t += delta
	if state == State.FALLEN:
		lean = lerpf(_lean_from, FALL_LEAN, _smooth(minf(1.0, _t / 0.45)))
		steer = move_toward(steer, deg_to_rad(28.0), delta * 2.0)
	_wheel_spin = move_toward(_wheel_spin, 0.0, delta * 6.0)
	if _wheel_spin > 0.0:
		wheel_angle += _wheel_spin * delta
	if state == State.FALLEN or _wheel_spin > 0.0:
		_apply_visuals()


func _process(_delta: float) -> void:
	if modifier != null:
		var w := pose_weight()
		modifier.influence = w
		modifier.active = w > 0.0


# back: S alone (no W, no Space) walks the bike back once it is (nearly)
# stopped. Keyboard only: the race hold and the autopilot drive the bike
# through input_override and never walk it back.
func _read_input() -> Dictionary:
	if not input_override.is_empty():
		return {
			"throttle": float(input_override.get("throttle", 0.0)),
			"steer": float(input_override.get("steer", 0.0)),
			"brake": float(input_override.get("brake", 0.0)),
			"hard": bool(input_override.get("hard", false)),
			"sprint": bool(input_override.get("sprint", false)),
			"back": false,
		}
	var fwd := preload("res://game/MovementInput.gd").pressed("move_forward")
	var s := preload("res://game/MovementInput.gd").pressed("move_back")
	var hard := Input.is_action_pressed("move_jump")
	return {
		"throttle": 1.0 if fwd else 0.0,
		"steer": preload("res://game/MovementInput.gd").axis("move_right", "move_left"),
		"brake": 1.0 if s else 0.0,
		"hard": hard,
		"sprint": Input.is_action_pressed("move_run"),
		"back": s and not fwd and not hard,
	}


func _move(delta: float, throttle: float, brake: float, hard: bool, sprint: bool, steer_in: float, back := false) -> void:
	var body: CharacterBody3D = game.player
	var p := body.global_position
	var fwd := Vector3(sin(heading), 0.0, cos(heading))
	# ground under both wheels
	var ax := _axle_points(p, fwd)
	var rear := _ground_at(ax[0], p.y)
	var front := _ground_at(ax[1], p.y)
	var slope := clampf((front - rear) / _wheelbase(), -1.5, 1.5)
	var slope_sin := sin(atan(slope))
	var m = game.mountains
	var in_mtn: bool = m != null and m.ok and m.in_zone(p.x, p.z)
	# a transit road that crosses the mountain zone is as good as the footpath:
	# no rough-ground drag, and its cut banks don't throw the rider
	var on_path: bool = in_mtn and (m.mask_at(p.x, p.z).a > 0.35 or (game.transit != null and game.transit.on_road(p.x, p.z, 2.0)))
	var rough := in_mtn and not on_path
	# S at a stop walks the bike back (its own rule: step_speed never goes
	# below 0); a backward speed always returns to 0 through it
	var walking := speed < 0.0 or (back and speed < BikeRules.REVERSE_FROM)
	if walking:
		speed = BikeRules.step_reverse(speed, back, delta)
	else:
		speed = BikeRules.step_speed(speed, throttle, brake, hard, sprint, slope_sin, delta, rough)
	if game.audio != null and state == State.RIDING and speed > 0.5:
		if brake > 0.3 and not _was_braking:
			game.audio.play_sfx("bike_brake", self)
		_was_braking = brake > 0.3
	else:
		_was_braking = false
	# steering: the fork turns toward the wanted angle, limited by speed
	var target := clampf(steer_in, -1.0, 1.0) * BikeRules.max_steer(absf(speed))
	steer = move_toward(steer, target, BikeRules.STEER_RATE * delta)
	var kappa := BikeRules.curvature(steer)
	# A bike only turns while it rolls — but a kid still pedalling (or pushing
	# it back) steers at a crawl: give the bars a minimum yaw speed so A/D is
	# never dead right after a scrape or at walking pace.
	var yaw_speed: float = speed
	if absf(speed) < BikeRules.PIVOT_SPEED and (throttle > BikeRules.PEDAL_MIN or walking):
		yaw_speed = BikeRules.PIVOT_SPEED * (-1.0 if speed < 0.0 else 1.0)
	heading = wrapf(heading + yaw_speed * kappa * delta, -PI, PI)
	_update_feet(delta, throttle, (walking and back) or speed < 0.0)
	var ride_lean := 0.0 if walking else BikeRules.lean(speed, kappa)
	lean = lerpf(lean, ride_lean + foot_tilt(), minf(1.0, delta * 6.0)) if state == State.RIDING else lean
	fwd = Vector3(sin(heading), 0.0, cos(heading))
	var dir := fwd * signf(speed) # the way the bike is rolling
	# body: the player's capsule and the long ride capsule, snapped to the floor
	var vy: float = -0.5 if body.is_on_floor() else body.velocity.y - game.GRAVITY * delta
	body.velocity = Vector3(fwd.x * speed, vy, fwd.z * speed)
	var before := body.global_position
	var v_before := speed
	_orient_ride_shape()
	body.move_and_slide()
	# walls: a hard hit throws the rider, a scrape loses the speed into it
	for i in body.get_slide_collision_count():
		var c := body.get_slide_collision(i)
		var n := c.get_normal()
		if n.y > 0.6:
			continue
		var into := -Vector3(n.x, 0.0, n.z).normalized().dot(dir)
		if into > 0.35:
			# into a wall the bike loses the speed going into it and rolls on along
			# it (no fall: being thrown off at every kerb and fence made riding a chore)
			speed = minf(speed, v_before * (1.0 - into)) if speed > 0.0 else maxf(speed, v_before * (1.0 - into))
	var moved := body.global_position - before
	var along := Vector2(moved.x, moved.z).dot(Vector2(fwd.x, fwd.z)) / maxf(delta, 1e-4)
	if along < speed - 0.5 and speed > 1.0:
		speed = maxf(0.0, along) # held up by something the slide didn't report
	# steep ground never throws the rider: the slope only slows the climb
	# (BikeRules.step_speed). The old 30-degree fall read the raw mountain height
	# field, which stays steep where the roads and verges were levelled, so it
	# threw the child off on gentle ground beside the road.
	if body.global_position.y < rear - 4.0:
		body.global_position.y = maxf(rear, front)
	# wheels and crank
	wheel_angle = wrapf(wheel_angle + spin_rate(speed) * delta, 0.0, TAU)
	var rpm := BikeRules.crank_rpm(speed, throttle) if state == State.RIDING else 0.0
	pedalling = rpm > 0.0
	if game.audio != null and state == State.RIDING:
		var loop_vol := lerpf(-6.0, 0.0, clampf(absf(speed) / 6.0, 0.0, 1.0))
		if pedalling:
			game.audio.play_loop("bike_chain", "bike_chain_loop", self, loop_vol)
			if game.audio.is_looping("bike_freewheel"):
				game.audio.stop_loop("bike_freewheel")
		elif absf(speed) > 0.2:
			game.audio.play_loop("bike_freewheel", "bike_freewheel_loop", self, loop_vol)
			if game.audio.is_looping("bike_chain"):
				game.audio.stop_loop("bike_chain")
		else:
			if game.audio.is_looping("bike_chain"):
				game.audio.stop_loop("bike_chain")
			if game.audio.is_looping("bike_freewheel"):
				game.audio.stop_loop("bike_freewheel")
	if pedalling:
		crank = wrapf(crank + rpm / 60.0 * TAU * delta, 0.0, TAU)
	elif foot_down > 0.05 and walk < 0.5:
		# a foot down: the other pedal comes round forward and up, ready to
		# push off (a back-pedal; the freewheel lets it)
		var park := PI * 0.38 if foot_side > 0.0 else PI * 1.38
		crank = wrapf(crank + clampf(wrapf(park - crank, -PI, PI), -delta * 3.0, delta * 3.0), 0.0, TAU)
	elif walk > 0.05:
		pass # walking it back: the pedals freewheel where they are
	else:
		# freewheeling: the feet come level (crank horizontal) and stay there
		var level := PI * 0.5 if absf(wrapf(crank - PI * 0.5, -PI, PI)) < PI * 0.5 else PI * 1.5
		crank = move_toward(crank, level, delta * 3.0) if absf(crank - level) < PI else level
	stand = move_toward(stand, 1.0 if sprinting and pedalling else 0.0, delta * 4.0)
	rock = sin(crank) * deg_to_rad(7.0) * stand
	# the bike sits on the ground under the body
	var q := body.global_position
	ax = _axle_points(q, fwd)
	rear = _ground_at(ax[0], q.y)
	front = _ground_at(ax[1], q.y)
	pitch = lerpf(pitch, atan2(front - rear, _wheelbase()), minf(1.0, delta * 12.0))
	_ground_y = (front + rear) * 0.5
	global_position = Vector3(q.x, _ground_y, q.z)
	rotation = Vector3(0.0, heading, 0.0)
	_apply_visuals()


# The foot-down blend: slower than FOOT_DOWN_SPEED without pedalling, a foot
# goes down (the left one, or the right when stopping in a right turn);
# walking back puts both down. Riding off lifts them back onto the pedals.
func _update_feet(delta: float, throttle: float, walking_back: bool) -> void:
	var stopped := absf(speed) < FOOT_DOWN_SPEED and throttle <= BikeRules.PEDAL_MIN
	if state == State.MOUNTING or state == State.DISMOUNTING:
		stopped = true
	if stopped and foot_down < 0.02 and walk < 0.02:
		foot_side = -1.0 if (steer < -0.15 or lean < deg_to_rad(-3.0)) else 1.0
	foot_down = move_toward(foot_down, 1.0 if stopped or walking_back else 0.0, delta * FOOT_DOWN_RATE)
	walk = move_toward(walk, 1.0 if walking_back else 0.0, delta * FOOT_DOWN_RATE)
	if walking_back:
		walk_dist += absf(speed) * delta


# The roll the planted foot holds the bike at (+ = left, like lean).
func foot_tilt() -> float:
	return FOOT_TILT * foot_side * _smooth(foot_down) * (1.0 - _smooth(walk))


# The rider's model in the bike frame; the camera swings round behind.
func _place_rider(delta: float) -> void:
	var visual: Node3D = game.player_visual
	if visual == null:
		return
	var target := frame.global_transform
	target.basis = target.basis.orthonormalized().scaled(Vector3.ONE * 0.94)
	var w := pose_weight()
	if state == State.MOUNTING or state == State.DISMOUNTING:
		var a: Transform3D = _visual_from if state == State.MOUNTING else _standing_transform()
		var b: Transform3D = target
		var k := w
		var qa := a.basis.orthonormalized().get_rotation_quaternion()
		var qb := b.basis.orthonormalized().get_rotation_quaternion()
		target = Transform3D(Basis(qa.slerp(qb, k)).scaled(Vector3.ONE * 0.94), a.origin.lerp(b.origin, k))
	visual.global_transform = target
	game.heading_angle = heading
	# The camera drifts round behind the bike only while it is rolling, and
	# never against the player: any look-around (the mouse moved cam_yaw since
	# we last set it) holds the drift off for CAM_HOLD seconds.
	if absf(angle_difference(game.cam_yaw, _cam_set)) > 0.0005 or game.dragging:
		_cam_hold = CAM_HOLD
	_cam_hold = maxf(0.0, _cam_hold - delta)
	if _cam_hold <= 0.0 and speed > 1.0 and not game.overview:
		game.cam_yaw = lerp_angle(game.cam_yaw, heading, minf(1.0, delta * CAM_FOLLOW * clampf(speed / 4.0, 0.0, 1.0)))
	_cam_set = game.cam_yaw


func _standing_transform() -> Transform3D:
	var left := Vector3(cos(heading), 0.0, -sin(heading))
	var o := global_position + left * LEFT_STEP
	o.y = game._ground_height(o.x, o.z, o.y + 0.5) if game != null else o.y
	o.y = maxf(o.y, global_position.y - 0.3)
	return Transform3D(Basis(Vector3.UP, heading).scaled(Vector3.ONE * 0.94), o)


# World targets for BikePose (read in the skeleton update, so they match the
# frame drawn this frame).
func rider_targets() -> Dictionary:
	if frame == null:
		return {}
	var fb := frame.global_basis.orthonormalized()
	var up := fb.y
	var ft := frame.global_transform
	var seat: Vector3 = geo.get("hip_seat", BikePose.HIP_SEAT) + BikePose.STAND_LIFT * stand + Vector3(-sin(crank) * 0.03 * stand, 0.0, 0.0)
	# a foot down: the hips slide off the saddle toward it; walking back,
	# forward astride the top tube
	var wk := _smooth(walk)
	var one := _smooth(foot_down) * (1.0 - wk)
	seat += Vector3(HIP_SLIDE.x * foot_side, HIP_SLIDE.y, HIP_SLIDE.z) * one + WALK_HIP * wk
	var pedals := [pedal_l, pedal_r]
	var d := {
		"fwd": fb.z, "up": up, "lean": lean, "steer": steer, "stand": stand,
		"rock": rock - foot_tilt() * 0.85, # the body stays near upright on the tilted bike
		"upright": maxf(one, wk),
		"grip_phi": 25.0,
	}
	var drop := 0.0 # the hips go lower still where the ground is (a kerb, grass beside the road)
	for i in 2:
		var side := "l" if i == 0 else "r"
		var sgn := 1.0 if i == 0 else -1.0
		var pedal: Node3D = pedals[i]
		var ball: Vector3 = pedal.global_position + up * BikePose.SOLE
		var fdir: Vector3 = fb * BikePose.foot_dir(crank, sgn, pedalling)
		# how far this foot is down on the ground: the planted side's, or
		# both walking back
		var w := maxf(one if sgn == foot_side else 0.0, wk)
		if w > 0.0:
			var g := ground_foot(sgn, wk)
			var arc := sin(w * PI) * 0.06 # lifted clear of the pedal on its way
			ball = ball.lerp(g[0], w) + Vector3.UP * arc
			fdir = fdir.lerp(g[1], w).normalized()
			drop = maxf(drop, _hip_drop(ft * seat + fb.x * sgn * modifier.hip_half, ball - fdir * modifier.foot_len, up) if modifier != null else 0.0)
		d["ball_" + side] = ball
		d["foot_dir_" + side] = fdir
		d["down_" + side] = w
		var grip: Node3D = grip_l if i == 0 else grip_r
		d["grip_" + side] = grip.global_position
		d["grip_dir_" + side] = grip.global_basis.z.normalized()
	d["hip"] = ft * (seat - Vector3(0.0, drop, 0.0))
	return d


# How far (m, along the frame's up) the hip joint has to come down so the
# ankle is inside the leg's reach with the knee still a little bent.
func _hip_drop(joint: Vector3, ankle: Vector3, up: Vector3) -> float:
	var r: float = modifier.leg_reach * 0.965
	var v := joint - ankle
	if r <= 0.0 or v.length() <= r:
		return 0.0
	var b := v.dot(up)
	var disc := b * b - v.length_squared() + r * r
	return clampf(b - sqrt(disc) if disc >= 0.0 else b, 0.0, 0.18)


# A foot on the ground beside the bike: [ball joint world position, foot
# direction]. sgn +1 left / -1 right; wk (walking back) brings it inward,
# onto tiptoe, and steps it with the distance walked. The ground is the
# drawn surface under the foot (a physics ray: roads and yards are solid
# where they are drawn).
func ground_foot(sgn: float, wk := 0.0) -> Array:
	var h := Basis(Vector3.UP, heading)
	var out := lerpf(FOOT_OUT, WALK_OUT, wk)
	var z := FOOT_Z
	var lift := 0.0
	if wk > 0.0:
		# a planted foot stays put on the ground while the bike rolls back
		# past it (stance, 60% of the cycle), then steps back (swing)
		var u := fposmod(walk_dist / WALK_STRIDE + (0.0 if sgn > 0.0 else 0.5), 1.0)
		var reach := WALK_STRIDE * 0.6
		var zz := -reach * 0.5 + u * WALK_STRIDE if u < 0.6 else reach * 0.5 - reach * (u - 0.6) / 0.4
		z += zz * wk
		lift = (sin((u - 0.6) / 0.4 * PI) * WALK_LIFT if u >= 0.6 else 0.0) * wk
	var p := global_position + h * Vector3(sgn * out, 0.0, z)
	p.y = _ground_at(p, global_position.y) + SOLE_GROUND + lift
	# flat on the ground, toes a little out; on tiptoe walking back
	var pitch := deg_to_rad(lerpf(27.0, 48.0, wk))
	var dir := h * Vector3(sgn * 0.22, 0.0, 1.0).normalized()
	return [p, (dir * cos(pitch) + Vector3.DOWN * sin(pitch)).normalized()]


func _apply_visuals() -> void:
	if frame == null:
		return
	var lift := 0.05 * clampf(lean / FALL_LEAN, 0.0, 1.0) if state == State.FALLEN else 0.0
	frame.transform = Transform3D(Basis(Vector3.RIGHT, -pitch) * Basis(Vector3.BACK, -lean), Vector3(0.0, lift, 0.0))
	rear_wheel.rotation = Vector3(wheel_angle, 0.0, 0.0)
	front_wheel.rotation = Vector3(wheel_angle, 0.0, 0.0)
	steer_node.rotation = Vector3(0.0, steer, 0.0)
	crank_node.rotation = Vector3(crank, 0.0, 0.0)
	pedal_l.rotation = Vector3(-crank, 0.0, 0.0)
	pedal_r.rotation = Vector3(-crank, 0.0, 0.0)
	kickstand.visible = state == State.PARKED


func _follow_ground(snap: bool) -> void:
	var fwd := Vector3(sin(heading), 0.0, cos(heading))
	var p := _pos()
	var ax := _axle_points(p, fwd)
	var rear := _ground_at(ax[0], p.y)
	var front := _ground_at(ax[1], p.y)
	pitch = atan2(front - rear, _wheelbase())
	_ground_y = (front + rear) * 0.5
	if snap:
		_set_pos(Vector3(p.x, _ground_y, p.z))


# Ground height under a wheel: a physics ray (roads, bridges, the yard's
# bricks, the mountain's HeightMapShape3D), else _ground_height.
func _ground_at(p: Vector3, ref_y: float) -> float:
	var fallback: float = game._ground_height(p.x, p.z, ref_y + 0.5) if game != null else p.y
	if not is_inside_tree():
		return fallback
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(Vector3(p.x, ref_y + 0.9, p.z), Vector3(p.x, ref_y - 2.5, p.z))
	q.exclude = _ray_exclude()
	var hit := space.intersect_ray(q)
	if hit.is_empty():
		return fallback
	# roads, yards and floors are solid where they are drawn (_ground_cover_setup)
	return float(hit.position.y)


func _blocked(a: Vector3, b: Vector3) -> bool:
	if not is_inside_tree():
		return false
	var q := PhysicsRayQueryParameters3D.create(a + Vector3(0.0, 0.6, 0.0), b + Vector3(0.0, 0.6, 0.0))
	q.exclude = _ray_exclude()
	return not get_world_3d().direct_space_state.intersect_ray(q).is_empty()


func _ray_exclude() -> Array[RID]:
	var ex: Array[RID] = []
	if game != null and game.player != null:
		ex.append(game.player.get_rid())
	if body != null:
		ex.append(body.get_rid())
	return ex


# The parked (or fallen) bike's collider: a slim box along the frame, in the
# frame so it lies down with a fallen bike. Off while it's being ridden (the
# rider's own capsules collide then).
func _set_solid(on: bool) -> void:
	if body == null:
		return
	for cs in body.get_children():
		if cs is CollisionShape3D:
			(cs as CollisionShape3D).set_deferred("disabled", not on)


func _build_body() -> void:
	body = StaticBody3D.new()
	body.name = "BikeBody"
	if geo.get("meshy", false):
		# the frame's own shape, cell by cell (MeshyFit.boxes_of), the bars and
		# fork as their own cells, the saddle, and a slab through each wheel
		var part: Dictionary = geo.parts
		var boxes: Array = MeshyFit.hull_boxes(MESHY, 6, 3, 0.0, 0.012)
		for k in ["steer", "saddle"]:
			var pp: Array = MeshyFit.piece_points(part[k])
			var n := 3 if k == "steer" else 1
			boxes.append_array(MeshyFit.boxes_of(pp[0], pp[1], n, n, 0.0, 0.012))
		for k in ["rear", "front"]:
			var c: Vector3 = part[k].centre
			boxes.append([c, Vector3(0.05, c.y * 2.0, c.y * 2.0)])
		for i in boxes.size():
			var cs := CollisionShape3D.new()
			cs.name = "Box%d" % i
			var box := BoxShape3D.new()
			box.size = boxes[i][1]
			cs.shape = box
			cs.position = boxes[i][0]
			body.add_child(cs)
			if _body_shape == null:
				_body_shape = cs
	else:
		_body_shape = CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(0.16, 0.75, 1.45)
		_body_shape.shape = box
		_body_shape.position = Vector3(0.0, 0.47, 0.0)
		body.add_child(_body_shape)
	frame.add_child(body)


func _set_hand_visible(v: bool) -> void:
	var info: Dictionary = game.player_rig.get("realism", {})
	var hand = info.get("hand_r")
	if hand != null and is_instance_valid(hand):
		hand.visible = v


# A long capsule along the bike, above the ground, so the front wheel and
# the rack don't pass into walls (the body's own capsule is at the saddle).
func _add_ride_shape() -> void:
	if _ride_shape != null or game.player == null:
		return
	_ride_shape = CollisionShape3D.new()
	_ride_shape.name = "BikeShape"
	# from the rear tyre to the front tyre of this bike (its own axles and wheels)
	var cap := CapsuleShape3D.new()
	cap.radius = 0.2
	cap.height = (float(geo.front_z) - float(geo.rear_z) + 2.0 * float(geo.wheel_r)) * scale.x
	_ride_shape.shape = cap
	game.player.add_child(_ride_shape)
	_orient_ride_shape()


func _orient_ride_shape() -> void:
	if _ride_shape != null:
		var mid := (float(geo.front_z) + float(geo.rear_z)) * 0.5 * scale.x
		_ride_shape.transform = Transform3D(Basis(Vector3.UP, heading) * Basis(Vector3.RIGHT, PI * 0.5), Vector3(sin(heading) * mid, 0.6, cos(heading) * mid))


# The rider lets go without stepping off (the bike is moved away): the pose,
# the ride shape and the hidden hand tool are undone.
func _release_rider() -> void:
	if modifier != null:
		modifier.active = false
		modifier.influence = 0.0
	_remove_ride_shape()
	_set_hand_visible(true)
	if game != null and game.player_visual != null:
		game.player_visual.transform = Transform3D(Basis(Vector3.UP, heading).scaled(Vector3.ONE * 0.94), Vector3.ZERO)


func _remove_ride_shape() -> void:
	if _ride_shape != null:
		_ride_shape.queue_free()
		_ride_shape = null


func _ensure_rig() -> bool:
	if modifier != null:
		return true
	var info: Dictionary = game.player_rig.get("realism", {})
	if info.is_empty() and game.has_method("_player_hand"):
		game._player_hand()
		info = game.player_rig.get("realism", {})
	var model: Node3D = info.get("model")
	var anim: AnimationPlayer = info.get("anim")
	if model == null or anim == null:
		return false
	var skels := model.find_children("", "Skeleton3D", true, false)
	if skels.is_empty():
		return false
	_skel = skels[0]
	modifier = BikePose.new()
	modifier.name = "BikePose"
	modifier.bike = self
	modifier.setup(_skel, anim)
	modifier.active = false
	modifier.influence = 0.0
	_skel.add_child(modifier)
	return true


static func _smooth(x: float) -> float:
	var t := clampf(x, 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


# --- mesh --------------------------------------------------------------------

func _mat(key: String) -> StandardMaterial3D:
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	match key:
		"paint": # black enamel
			m.albedo_color = Color(0.035, 0.036, 0.04)
			m.metallic = 0.2
			m.roughness = 0.28
			m.clearcoat_enabled = true
			m.clearcoat = 0.6
			m.clearcoat_roughness = 0.2
		"gold": # the gold pinstripe bands
			m.albedo_color = Color(0.83, 0.64, 0.26)
			m.metallic = 0.9
			m.roughness = 0.35
		"chrome":
			m.albedo_color = Color(0.78, 0.79, 0.8)
			m.metallic = 1.0
			m.roughness = 0.18
		"steel": # chain, spokes, spring coils: duller
			m.albedo_color = Color(0.55, 0.56, 0.57)
			m.metallic = 0.9
			m.roughness = 0.4
		"chain":
			m.albedo_color = Color(0.16, 0.15, 0.14)
			m.metallic = 0.8
			m.roughness = 0.55
		"rubber":
			m.albedo_color = Color(0.06, 0.06, 0.06)
			m.roughness = 0.85
		"grip":
			m.albedo_color = Color(0.1, 0.09, 0.08)
			m.roughness = 0.7
		"leather":
			m.albedo_color = Color(0.3, 0.17, 0.09)
			m.roughness = 0.55
		"reflector":
			m.albedo_color = Color(0.75, 0.08, 0.05)
			m.roughness = 0.3
			m.emission_enabled = true
			m.emission = Color(0.25, 0.02, 0.0)
	_mats[key] = m
	return m


class Geo:
	var sts := {}

	func st(m: Material) -> SurfaceTool:
		if not sts.has(m):
			var s := SurfaceTool.new()
			s.begin(Mesh.PRIMITIVE_TRIANGLES)
			sts[m] = s
		return sts[m]

	func commit() -> ArrayMesh:
		var mesh: ArrayMesh = null
		for m in sts:
			var s: SurfaceTool = sts[m]
			s.set_material(m)
			mesh = s.commit(mesh)
		return mesh


func _mesh_node(parent: Node3D, g: Geo, node_name: String) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = g.commit()
	parent.add_child(mi)
	return mi


# One triangle with per-vertex normals, wound clockwise as seen from the
# side its normals face (Godot's front face).
static func _tri(s: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, na: Vector3, nb: Vector3, nc: Vector3) -> void:
	if (b - a).cross(c - a).dot(na + nb + nc) > 0.0:
		var t := b
		b = c
		c = t
		var tn := nb
		nb = nc
		nc = tn
	s.set_normal(na)
	s.add_vertex(a)
	s.set_normal(nb)
	s.add_vertex(b)
	s.set_normal(nc)
	s.add_vertex(c)


static func _quad(s: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3) -> void:
	_tri(s, a, b, c, n, n, n)
	_tri(s, a, c, d, n, n, n)


static func _perp(d: Vector3) -> Vector3:
	return d.cross(Vector3.UP if absf(d.y) < 0.9 else Vector3.RIGHT).normalized()


# A smooth tube through `pts` (radius r, n sides), rings carried along by
# parallel transport; closed joins the last point back to the first.
static func _path(s: SurfaceTool, pts: Array, r: float, n: int, closed := false, caps := true) -> void:
	var count := pts.size()
	if count < 2:
		return
	var rings: Array = []
	var normals: Array = []
	var u := Vector3.ZERO
	for i in count:
		var p: Vector3 = pts[i]
		var t: Vector3
		if closed:
			t = (pts[(i + 1) % count] as Vector3) - (pts[(i - 1 + count) % count] as Vector3)
		elif i == 0:
			t = (pts[1] as Vector3) - p
		elif i == count - 1:
			t = p - (pts[i - 1] as Vector3)
		else:
			t = (pts[i + 1] as Vector3) - (pts[i - 1] as Vector3)
		t = t.normalized()
		if i == 0:
			u = _perp(t)
		else:
			u = (u - t * u.dot(t)).normalized()
		var w := t.cross(u)
		var ring: Array = []
		var nr: Array = []
		for k in n:
			var ang := TAU * float(k) / float(n)
			var nn := u * cos(ang) + w * sin(ang)
			ring.append(p + nn * r)
			nr.append(nn)
		rings.append(ring)
		normals.append(nr)
	var segs := count if closed else count - 1
	for i in segs:
		var j := (i + 1) % count
		for k in n:
			var k2 := (k + 1) % n
			_tri(s, rings[i][k], rings[j][k], rings[j][k2], normals[i][k], normals[j][k], normals[j][k2])
			_tri(s, rings[i][k], rings[j][k2], rings[i][k2], normals[i][k], normals[j][k2], normals[i][k2])
	if caps and not closed:
		for e in [0, count - 1]:
			var c: Vector3 = pts[e]
			var d: Vector3 = ((pts[1] as Vector3) - (pts[0] as Vector3)).normalized() * -1.0 if e == 0 else ((pts[e] as Vector3) - (pts[e - 1] as Vector3)).normalized()
			for k in n:
				_tri(s, c, rings[e][k], rings[e][(k + 1) % n], d, d, d)


static func _tube(s: SurfaceTool, a: Vector3, b: Vector3, r: float, n := 10) -> void:
	_path(s, [a, b], r, n)


# A circle of radius R round the X axis through c (a wheel-plane ring).
static func _ring_pts(c: Vector3, radius: float, seg: int, a0 := 0.0, a1 := TAU) -> Array:
	var pts: Array = []
	var full := is_equal_approx(a1 - a0, TAU)
	var last := seg if full else seg + 1
	for i in last:
		var a := a0 + (a1 - a0) * float(i) / float(seg)
		pts.append(c + Vector3(0.0, cos(a) * radius, sin(a) * radius))
	return pts


static func _box(s: SurfaceTool, c: Vector3, h: Vector3, b: Basis = Basis.IDENTITY) -> void:
	var ax := [b.x.normalized(), b.y.normalized(), b.z.normalized()]
	var he := [h.x, h.y, h.z]
	for f in 3:
		for sg in [-1.0, 1.0]:
			var n: Vector3 = ax[f] * sg
			var u: Vector3 = ax[(f + 1) % 3] * he[(f + 1) % 3]
			var v: Vector3 = ax[(f + 2) % 3] * he[(f + 2) % 3]
			var o: Vector3 = c + n * he[f]
			_quad(s, o - u - v, o + u - v, o + u + v, o - u + v, n)


# A curved mudguard: a shallow channel of radius R round the X axis
# through c, from angle a0 to a1 (0 = up, + = forward), both faces.
static func _guard(s: SurfaceTool, c: Vector3, radius: float, half_w: float, a0: float, a1: float, seg: int) -> void:
	var prof := [[-half_w, -0.012], [-half_w * 0.6, 0.0], [half_w * 0.6, 0.0], [half_w, -0.012]]
	for i in seg:
		var t0 := a0 + (a1 - a0) * float(i) / float(seg)
		var t1 := a0 + (a1 - a0) * float(i + 1) / float(seg)
		for k in prof.size() - 1:
			var pa: Array = prof[k]
			var pb: Array = prof[k + 1]
			var q := []
			for t in [t0, t1]:
				var radial := Vector3(0.0, cos(t), sin(t))
				q.append(c + Vector3(pa[0], 0.0, 0.0) + radial * (radius + float(pa[1])))
				q.append(c + Vector3(pb[0], 0.0, 0.0) + radial * (radius + float(pb[1])))
			var mid_t := (t0 + t1) * 0.5
			var nr := Vector3(0.0, cos(mid_t), sin(mid_t))
			var side := Vector3(signf(float(pa[0]) + float(pb[0])) * 0.6, 0.0, 0.0)
			var n := (nr + side).normalized()
			_quad(s, q[0], q[1], q[3], q[2], n)
			_quad(s, q[0], q[2], q[3], q[1], -n)


func _build() -> void:
	frame = Node3D.new()
	frame.name = "Frame"
	add_child(frame)
	if not (MeshyFit.has(MESHY) and _build_meshy()):
		_build_frame()
		_build_wheels()
		_build_steer()
		_build_crank(BikePose.BB, BikePose.CRANK_LEN, BikePose.PEDAL_X, true)
	_build_body()
	_apply_visuals()


# Wheel spin rate (rad/s) at ground speed v for this bike's own wheels.
func spin_rate(v: float) -> float:
	return v / (float(geo.get("wheel_r", BikePose.WHEEL_R)) * scale.x)


# The ground points under the rear / front axle for a bike at p facing fwd.
func _axle_points(p: Vector3, fwd: Vector3) -> Array:
	return [p + fwd * float(geo.rear_z) * scale.x, p + fwd * float(geo.front_z) * scale.x]


# The scale that gives a rider of another build the hip-to-pedal reach the
# bike was first tuned for (BikePose's village child, x1.18 for a grown-up):
# NpcLife's and the races' riders.
func rider_scale(grown_up: bool) -> float:
	return (1.18 if grown_up else 1.0) * _leg_span(BikePose.HIP_SEAT, BikePose.BB, BikePose.CRANK_LEN) / maxf(_leg_span(geo.get("hip_seat", BikePose.HIP_SEAT), geo.get("bb", BikePose.BB), float(geo.get("crank", BikePose.CRANK_LEN))), 0.1)


# The bike's scale for a rider whose thigh + calf is `leg` metres (BikePose.
# leg_length): the hip seat to the low pedal is LEG_K legs, the ratio the
# player's own bike was fitted to (0.577 m for the Meshy child's 0.499 m leg:
# the foot and ankle make up the rest). Falls back to rider_scale().
const LEG_K := 1.156


func fit_leg(leg: float, grown_up: bool) -> float:
	if leg <= 0.05:
		return rider_scale(grown_up)
	return leg * LEG_K / maxf(_leg_span(geo.get("hip_seat", BikePose.HIP_SEAT), geo.get("bb", BikePose.BB), float(geo.get("crank", BikePose.CRANK_LEN))), 0.1)


# Hip seat to the pedal at the bottom of its turn: the leg a rider needs.
static func _leg_span(hip: Vector3, bb: Vector3, crank: float) -> float:
	return hip.distance_to(bb - Vector3(0.0, crank, 0.0))


func _wheelbase() -> float:
	return (float(geo.front_z) - float(geo.rear_z)) * scale.x


# The Meshy roadster (tools/meshy_assets.py, fit in assets/meshy/fit.json): the
# frame drawn as the fitted body, its own wheels, fork-and-bars and saddle cut
# away as pieces (the wheels spin, the fork turns about the head tube's axis,
# the saddle sits lower on its post for a child), the crank and pedals drawn
# in code at its bottom bracket (the pose needs them where the solver says).
# False when a piece is missing: the drawn-in-code bike is built instead.
func _build_meshy() -> bool:
	var f := MeshyFit.fitted(MESHY)
	var sp := MeshyFit.spec(MESHY)
	var pcs: Array = f.get("pieces", [])
	var names: Array = sp.get("parts", [])
	var part := {}
	var shift := Vector3.ZERO
	for i in mini(pcs.size(), names.size()):
		if (pcs[i] as Dictionary).is_empty():
			continue
		part[str(names[i])] = pcs[i]
		var cut = (sp.cut as Array)[i]
		if str(names[i]) == "saddle" and cut is Dictionary and (cut as Dictionary).has("shift"):
			shift = Vector3(float(cut.shift[0]), float(cut.shift[1]), float(cut.shift[2]))
	var rd: Dictionary = sp.get("rider", {})
	if not (part.has("rear") and part.has("front") and part.has("steer") and part.has("saddle")) or rd.is_empty():
		return false
	var mi := MeshyFit.instance(MESHY)
	mi.name = "FrameMesh"
	frame.add_child(mi)
	_piece_node(frame, part.saddle, "SaddleMesh")
	rear_wheel = Node3D.new()
	rear_wheel.name = "RearWheel"
	rear_wheel.position = part.rear.centre
	frame.add_child(rear_wheel)
	_piece_node(rear_wheel, part.rear, "RearWheelMesh", false)
	front_wheel = Node3D.new()
	front_wheel.name = "FrontWheel"
	_piece_node(front_wheel, part.front, "FrontWheelMesh", false)
	# the fork, bars, front mudguard and lamp turn about the head tube's axis
	var ax: Array = sp.get("steer_axis", [0.0, 1.0])
	var tilt := atan2(float(ax[0]), float(ax[1]))
	var pivot: Vector3 = part.steer.centre
	steer_pivot = Node3D.new()
	steer_pivot.name = "SteerPivot"
	steer_pivot.transform = Transform3D(Basis(Vector3.RIGHT, -tilt), pivot)
	frame.add_child(steer_pivot)
	steer_node = Node3D.new()
	steer_node.name = "Steer"
	steer_pivot.add_child(steer_node)
	var local := Node3D.new()
	local.name = "Geo"
	local.transform = steer_pivot.transform.affine_inverse()
	steer_node.add_child(local)
	_piece_node(local, part.steer, "ForkMesh")
	front_wheel.position = part.front.centre
	local.add_child(front_wheel)
	# grip markers on the model's own grips (+Z along the grip toward the stem)
	for side in ["l", "r"]:
		var g: Array = rd["grip_" + side]
		var g0 := MeshyFit.at(MESHY, Vector3(float(g[0][0]), float(g[0][1]), float(g[0][2])))
		var g1 := MeshyFit.at(MESHY, Vector3(float(g[1][0]), float(g[1][1]), float(g[1][2])))
		var sx := signf(g1.x)
		var dir := (g0 - g1).normalized()
		var sv := Vector3(sx, 0.0, 0.0).cross(dir).normalized()
		var marker := Node3D.new()
		marker.name = "Grip_L" if side == "l" else "Grip_R"
		marker.transform = Transform3D(Basis(sv.cross(dir).normalized(), sv, dir), g0.lerp(g1, 0.52))
		local.add_child(marker)
		if side == "l":
			grip_l = marker
		else:
			grip_r = marker
	var bbm: Array = rd.bb
	var bb := MeshyFit.at(MESHY, Vector3(float(bbm[0]), float(bbm[1]), float(bbm[2])))
	bb.x = 0.0
	_build_crank(bb, float(rd.get("crank", BikePose.CRANK_LEN)), float(rd.get("pedal_x", BikePose.PEDAL_X)), false)
	_build_kickstand(Vector3(0.035, bb.y - 0.01, bb.z - 0.15))
	var sit: Array = rd.sit
	var seat_top := MeshyFit.at(MESHY, Vector3(float(sit[0]), float(sit[1]), float(sit[2])) + shift)
	seat_top.x = 0.0
	var rc: Vector3 = part.rear.centre
	var fc: Vector3 = part.front.centre
	geo = {"rear_z": rc.z, "front_z": fc.z, "wheel_r": (rc.y + fc.y) * 0.5, "meshy": true, "parts": part, "bb": bb, "crank": float(rd.get("crank", BikePose.CRANK_LEN)),
		"saddle_top": seat_top, "hip_seat": seat_top + (BikePose.HIP_SEAT - BikePose.SADDLE_TOP)}
	return true


func _piece_node(parent: Node3D, pc: Dictionary, node_name: String, at_centre := true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = pc.mesh
	mi.set_meta("realism_keep", true)
	if at_centre:
		mi.position = pc.centre
	parent.add_child(mi)
	return mi


func _build_frame() -> void:
	var g := Geo.new()
	var paint := g.st(_mat("paint"))
	var chrome := g.st(_mat("chrome"))
	var gold := g.st(_mat("gold"))
	var bb := BikePose.BB
	var ra := BikePose.REAR_AXLE
	var u := Vector3(0.0, cos(STEER_AXIS_TILT), -sin(STEER_AXIS_TILT))
	var ht_lo := STEER_BASE + u * 0.27
	var ht_hi := STEER_BASE + u * 0.4
	var seat_dir := (BikePose.SADDLE_TOP - bb).normalized()
	var st_top := bb + seat_dir * 0.37 # seat cluster
	# main triangle
	_tube(paint, bb, st_top, 0.015)
	_tube(paint, st_top + Vector3(0.0, 0.0, 0.004), ht_hi - u * 0.02, 0.014)
	_tube(paint, bb, ht_lo + u * 0.015, 0.017)
	_tube(paint, ht_lo - u * 0.015, ht_hi + u * 0.01, 0.02)
	# rear triangle: chain stays and seat stays, a pair each side
	for sx in [-1.0, 1.0]:
		var drop := ra + Vector3(sx * 0.052, 0.0, 0.0)
		_path(paint, [bb + Vector3(sx * 0.02, 0.0, -0.02), bb.lerp(drop, 0.35) + Vector3(sx * 0.03, 0.0, 0.0), drop], 0.009, 8)
		_path(paint, [st_top + Vector3(sx * 0.015, -0.02, -0.01), st_top.lerp(drop, 0.3) + Vector3(sx * 0.03, 0.0, 0.0), drop], 0.008, 8)
		_box(paint, drop, Vector3(0.006, 0.02, 0.02)) # dropout
	# bottom bracket shell, seat post and head badge bands
	_tube(paint, bb + Vector3(0.045, 0.0, 0.0), bb - Vector3(0.045, 0.0, 0.0), 0.022, 12)
	_tube(chrome, st_top - seat_dir * 0.02, BikePose.SADDLE_TOP - Vector3(0.0, 0.035, 0.0), 0.011)
	for t in [0.18, 0.72]:
		var q := bb.lerp(ht_lo, t)
		var d := (ht_lo - bb).normalized()
		_tube(gold, q - d * 0.006, q + d * 0.006, 0.0185, 12)
	for t in [0.05, 0.95]:
		var q := ht_lo.lerp(ht_hi, t)
		_tube(gold, q - u * 0.004, q + u * 0.004, 0.0215, 12)
	var sd := (st_top - bb).normalized()
	_tube(gold, st_top - sd * 0.05, st_top - sd * 0.042, 0.0165, 12)
	# saddle: a sprung leather roadster saddle on two coil springs
	var sc := BikePose.SADDLE_TOP
	_saddle(g.st(_mat("leather")), sc)
	var steel := g.st(_mat("steel"))
	for sx in [-1.0, 1.0]:
		var base := sc + Vector3(sx * 0.04, -0.055, -0.07)
		var coil: Array = []
		for i in 25:
			var a := float(i) / 24.0 * TAU * 4.0
			coil.append(base + Vector3(cos(a) * 0.012, float(i) / 24.0 * 0.042, sin(a) * 0.012))
		_path(steel, coil, 0.0022, 5)
		_tube(chrome, base + Vector3(0.0, -0.004, 0.0), sc - Vector3(0.0, 0.04, -0.02), 0.004, 6)
	_tube(chrome, sc + Vector3(0.0, -0.045, -0.08), sc + Vector3(0.0, -0.035, 0.06), 0.005, 6)
	# rear rack (chromed): a flat grid over the wheel, struts to the axle
	var rk_y := 0.6
	var rk_z0 := -0.2
	var rk_z1 := -0.72
	for sx in [-1.0, 1.0]:
		_tube(chrome, Vector3(sx * 0.075, rk_y, rk_z0), Vector3(sx * 0.075, rk_y, rk_z1), 0.006, 8)
		_path(chrome, [Vector3(sx * 0.075, rk_y, rk_z1 + 0.02), Vector3(sx * 0.07, 0.45, -0.62), ra + Vector3(sx * 0.06, 0.0, -0.01)], 0.005, 8)
		_path(chrome, [Vector3(sx * 0.075, rk_y, -0.42), Vector3(sx * 0.068, 0.46, -0.44), ra + Vector3(sx * 0.06, 0.01, 0.01)], 0.005, 8)
		_tube(chrome, Vector3(sx * 0.075, rk_y, rk_z0 + 0.01), st_top + Vector3(sx * 0.02, -0.01, -0.02), 0.005, 8)
	for i in 5:
		var z := lerpf(rk_z0 + 0.03, rk_z1 + 0.01, float(i) / 4.0)
		_tube(chrome, Vector3(-0.075, rk_y, z), Vector3(0.075, rk_y, z), 0.0045, 6)
	for x in [-0.025, 0.025]:
		_tube(chrome, Vector3(x, rk_y + 0.001, rk_z0), Vector3(x, rk_y + 0.001, rk_z1), 0.004, 6)
	# rear mudguard and the red reflector
	_guard(paint, ra, BikePose.WHEEL_R + 0.03, 0.03, deg_to_rad(15.0), deg_to_rad(-135.0), 22)
	_box(g.st(_mat("reflector")), ra + Vector3(0.0, 0.1, -0.33), Vector3(0.022, 0.028, 0.006), Basis(Vector3.RIGHT, deg_to_rad(-20.0)))
	# chain guard over the chain ring's top, chain and rear sprocket
	var cx := -0.05
	var ring_r := 0.075
	var cog_r := 0.032
	var chain := g.st(_mat("chain"))
	var loop: Array = []
	var bbc := Vector3(cx, bb.y, bb.z)
	var rac := Vector3(cx, ra.y, ra.z)
	var dz := rac.z - bbc.z
	var dy := rac.y - bbc.y
	var base_ang := atan2(dz, dy)
	for i in 13: # round the front of the chain ring
		var a := base_ang + PI * 0.5 + PI * float(i) / 12.0
		loop.append(bbc + Vector3(0.0, cos(a) * ring_r, sin(a) * ring_r))
	for i in 9: # round the back of the sprocket
		var a := base_ang - PI * 0.5 + PI * float(i) / 8.0
		loop.append(rac + Vector3(0.0, cos(a) * cog_r, sin(a) * cog_r))
	loop.reverse()
	_path(chain, loop, 0.0035, 4, true)
	_tube(steel, rac + Vector3(0.006, 0.0, 0.0), rac - Vector3(0.004, 0.0, 0.0), cog_r + 0.002, 16)
	_guard(paint, Vector3(cx - 0.012, bb.y, bb.z), ring_r + 0.022, 0.012, deg_to_rad(50.0), deg_to_rad(-40.0), 10)
	_mesh_node(frame, g, "FrameMesh")
	_build_kickstand(Vector3(0.04, 0.24, -0.2))


# The side stand (shown only while parked), from its pivot on the chain stay
# to a foot on the ground at the parked lean (frame roll undone).
func _build_kickstand(ksb: Vector3) -> void:
	var ks := Geo.new()
	kickstand = Node3D.new()
	kickstand.name = "Kickstand"
	frame.add_child(kickstand)
	var foot := Basis(Vector3.BACK, -PARK_LEAN).inverse() * Vector3(0.1, 0.012, ksb.z - 0.1)
	_tube(ks.st(_mat("chrome")), ksb, foot, 0.007, 8)
	_mesh_node(kickstand, ks, "KickstandMesh")


func _saddle(s: SurfaceTool, top: Vector3) -> void:
	# a leather top: narrow nose, wide rounded back, as a lofted shell
	var prof := [[-0.1, 0.075, 0.0], [-0.075, 0.08, 0.004], [-0.03, 0.068, 0.004], [0.02, 0.042, 0.0], [0.07, 0.024, -0.004], [0.11, 0.018, -0.008]]
	var rings: Array = []
	var ns: Array = []
	var sides := 12
	for pr in prof:
		var z: float = pr[0]
		var hw: float = pr[1]
		var ring: Array = []
		var nr: Array = []
		for k in sides:
			var a := TAU * float(k) / float(sides)
			var cy := cos(a)
			var sy := sin(a)
			# a flattened ellipse: 4.5 cm thick, rounded top
			var p := top + Vector3(sy * hw, float(pr[2]) - 0.0225 + cy * 0.0225, z)
			ring.append(p)
			nr.append(Vector3(sy / maxf(hw, 0.01), cy / 0.0225, 0.0).normalized())
		rings.append(ring)
		ns.append(nr)
	for i in rings.size() - 1:
		for k in sides:
			var k2 := (k + 1) % sides
			_tri(s, rings[i][k], rings[i + 1][k], rings[i + 1][k2], ns[i][k], ns[i + 1][k], ns[i + 1][k2])
			_tri(s, rings[i][k], rings[i + 1][k2], rings[i][k2], ns[i][k], ns[i + 1][k2], ns[i][k2])
	for e in [0, rings.size() - 1]:
		var c := Vector3.ZERO
		for q in rings[e]:
			c += q
		c /= float(sides)
		var d := Vector3(0.0, 0.0, -1.0 if e == 0 else 1.0)
		for k in sides:
			_tri(s, c, rings[e][k], rings[e][(k + 1) % sides], d, d, d)


func _wheel_mesh() -> ArrayMesh:
	var g := Geo.new()
	var r := BikePose.WHEEL_R
	var o := Vector3.ZERO
	_path(g.st(_mat("rubber")), _ring_pts(o, r - 0.017, 48), 0.017, 10, true)
	var chrome := g.st(_mat("chrome"))
	_path(chrome, _ring_pts(o, r - 0.036, 48), 0.0075, 6, true)
	_tube(chrome, Vector3(0.05, 0.0, 0.0), Vector3(-0.05, 0.0, 0.0), 0.012, 10)
	for sx in [-1.0, 1.0]:
		_tube(chrome, Vector3(sx * 0.03, 0.0, 0.0), Vector3(sx * 0.024, 0.0, 0.0), 0.024, 12)
	# 28 tangent-laced spokes, alternating flanges
	var steel := g.st(_mat("steel"))
	var n := 28
	for i in n:
		var a := TAU * float(i) / float(n)
		var sx := 1.0 if i % 2 == 0 else -1.0
		var lace := 0.55 * (1.0 if (i / 2) % 2 == 0 else -1.0)
		var hub := Vector3(sx * 0.027, cos(a + lace) * 0.021, sin(a + lace) * 0.021)
		var rim := Vector3(sx * 0.003, cos(a) * (r - 0.042), sin(a) * (r - 0.042))
		_tube(steel, hub, rim, 0.0016, 3)
	# the tyre valve
	_tube(chrome, Vector3(0.0, r - 0.045, 0.0), Vector3(0.0, r - 0.065, 0.0), 0.003, 5)
	return g.commit()


func _build_wheels() -> void:
	var mesh := _wheel_mesh()
	rear_wheel = Node3D.new()
	rear_wheel.name = "RearWheel"
	rear_wheel.position = BikePose.REAR_AXLE
	frame.add_child(rear_wheel)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	rear_wheel.add_child(mi)
	front_wheel = Node3D.new()
	front_wheel.name = "FrontWheel"
	var mf := MeshInstance3D.new()
	mf.mesh = mesh
	front_wheel.add_child(mf)


# The fork, front wheel, bars and grips turn about the steering axis. The
# steer pivot's +Y is that axis; "Geo" undoes the pivot so the parts are
# authored in the frame's own coordinates.
func _build_steer() -> void:
	steer_pivot = Node3D.new()
	steer_pivot.name = "SteerPivot"
	steer_pivot.transform = Transform3D(Basis(Vector3.RIGHT, -STEER_AXIS_TILT), STEER_BASE)
	frame.add_child(steer_pivot)
	steer_node = Node3D.new()
	steer_node.name = "Steer"
	steer_pivot.add_child(steer_node)
	var local := Node3D.new()
	local.name = "Geo"
	local.transform = steer_pivot.transform.affine_inverse()
	steer_node.add_child(local)
	var g := Geo.new()
	var paint := g.st(_mat("paint"))
	var chrome := g.st(_mat("chrome"))
	var u := Vector3(0.0, cos(STEER_AXIS_TILT), -sin(STEER_AXIS_TILT))
	var fa := BikePose.FRONT_AXLE
	var crown := STEER_BASE + u * 0.245
	# steerer and crown, the two fork blades raked forward to the axle
	_tube(chrome, crown, STEER_BASE + u * 0.43, 0.012)
	_box(paint, crown, Vector3(0.05, 0.012, 0.02), Basis(Vector3.RIGHT, -STEER_AXIS_TILT))
	for sx in [-1.0, 1.0]:
		var top := crown + Vector3(sx * 0.042, 0.0, 0.0)
		var tip := fa + Vector3(sx * 0.048, 0.0, 0.0)
		var mid := top.lerp(tip, 0.6) + Vector3(0.0, 0.0, 0.012)
		_path(paint, [top, top.lerp(mid, 0.5), mid, mid.lerp(tip, 0.6) + Vector3(0.0, 0.0, 0.01), tip], 0.011, 8)
		_box(paint, tip, Vector3(0.005, 0.016, 0.016))
	# stem up out of the head tube, the swept-back roadster bars
	var stem_top := STEER_BASE + u * 0.53
	_tube(chrome, STEER_BASE + u * 0.4, stem_top, 0.011)
	var clamp := stem_top + Vector3(0.0, 0.01, 0.045)
	_tube(chrome, stem_top, clamp, 0.01)
	var gy := 0.855
	for sx in [-1.0, 1.0]:
		# out, then swept back to grips angled ~40° from the bar's line
		var g0 := Vector3(sx * GRIP_X * 0.84, gy, 0.068)
		var g1 := Vector3(sx * GRIP_X * 1.2, gy + 0.004, 0.0)
		var bar := [clamp, clamp + Vector3(sx * 0.06, 0.004, 0.004), clamp + Vector3(sx * 0.115, 0.014, -0.02), Vector3(sx * 0.15, gy - 0.016, 0.16), Vector3(sx * 0.163, gy - 0.006, 0.11), g0 + (g0 - g1).normalized() * 0.012, g0, g1]
		_path(chrome, bar, 0.0105, 10)
		# rubber grip over the bar end, with a flared end cap
		_path(g.st(_mat("grip")), [g0, g0.lerp(g1, 0.5), g1], 0.0155, 10)
		_tube(g.st(_mat("grip")), g1, g1 + (g1 - g0).normalized() * 0.008, 0.019, 10)
		# grip marker: +Z runs along the grip toward the stem (the fist's index side)
		var marker := Node3D.new()
		marker.name = "Grip_L" if sx > 0.0 else "Grip_R"
		var dir := (g0 - g1).normalized()
		var side := Vector3(sx, 0.0, 0.0).cross(dir).normalized()
		marker.transform = Transform3D(Basis(side.cross(dir).normalized(), side, dir), g0.lerp(g1, 0.52))
		local.add_child(marker)
		if sx > 0.0:
			grip_l = marker
		else:
			grip_r = marker
	# a chromed bell on the left bar, the front mudguard and the lamp bracket
	var bell := Vector3(0.1, clamp.y + 0.03, clamp.z - 0.005)
	_path(chrome, [bell + Vector3(0.0, -0.016, 0.0), bell + Vector3(0.0, 0.0, 0.0), bell + Vector3(0.0, 0.008, 0.0)], 0.022, 12)
	_guard(paint, fa, BikePose.WHEEL_R + 0.03, 0.03, deg_to_rad(-80.0), deg_to_rad(60.0), 18)
	var lamp := crown + Vector3(0.0, 0.03, 0.07)
	_tube(chrome, crown + Vector3(0.0, 0.0, 0.015), lamp, 0.005, 6)
	_path(chrome, [lamp + Vector3(0.0, 0.0, -0.02), lamp + Vector3(0.0, 0.0, 0.01), lamp + Vector3(0.0, 0.0, 0.03)], 0.03, 14)
	_mesh_node(local, g, "ForkMesh")
	front_wheel.position = fa
	local.add_child(front_wheel)


# The crank at `bb`: arms of length L, pedals px out from the mid-plane, and
# the chain ring when the frame doesn't draw its own (`ring_on`).
func _build_crank(bb: Vector3, L: float, px: float, ring_on: bool) -> void:
	crank_node = Node3D.new()
	crank_node.name = "Crank"
	crank_node.position = bb
	frame.add_child(crank_node)
	var g := Geo.new()
	var chrome := g.st(_mat("chrome"))
	# chain ring (right side) with five spider arms, spindle, both crank arms
	if ring_on:
		var ring := g.st(_mat("steel"))
		_path(ring, _ring_pts(Vector3(-0.05, 0.0, 0.0), 0.073, 40), 0.0045, 5, true)
		_path(ring, _ring_pts(Vector3(-0.05, 0.0, 0.0), 0.062, 40), 0.0035, 5, true)
		for i in 5:
			var a := TAU * float(i) / 5.0
			_tube(ring, Vector3(-0.05, 0.0, 0.0), Vector3(-0.05, cos(a) * 0.064, sin(a) * 0.064), 0.005, 5)
	_tube(chrome, Vector3(0.062, 0.0, 0.0), Vector3(-0.066, 0.0, 0.0), 0.009, 8)
	_path(chrome, [Vector3(-0.062, 0.0, 0.0), Vector3(-0.068, L * 0.5, 0.0), Vector3(-0.07, L, 0.0)], 0.009, 8)
	_path(chrome, [Vector3(0.058, 0.0, 0.0), Vector3(0.064, -L * 0.5, 0.0), Vector3(0.066, -L, 0.0)], 0.009, 8)
	_mesh_node(crank_node, g, "CrankMesh")
	var pm := _pedal_mesh()
	pedal_r = Node3D.new()
	pedal_r.name = "PedalR"
	pedal_r.position = Vector3(-px, L, 0.0)
	crank_node.add_child(pedal_r)
	pedal_l = Node3D.new()
	pedal_l.name = "PedalL"
	pedal_l.position = Vector3(px, -L, 0.0)
	crank_node.add_child(pedal_l)
	for pn in [pedal_l, pedal_r]:
		var mi := MeshInstance3D.new()
		mi.mesh = pm
		pn.add_child(mi)


func _pedal_mesh() -> ArrayMesh:
	# block pedal: rubber tread between chromed end plates, on its spindle
	var g := Geo.new()
	var chrome := g.st(_mat("chrome"))
	_tube(chrome, Vector3(0.045, 0.0, 0.0), Vector3(-0.045, 0.0, 0.0), 0.005, 6)
	for sx in [-1.0, 1.0]:
		_box(chrome, Vector3(sx * 0.038, 0.0, 0.0), Vector3(0.003, 0.012, 0.03))
	var rub := g.st(_mat("rubber"))
	for sy in [-1.0, 1.0]:
		_box(rub, Vector3(0.0, sy * 0.008, 0.0), Vector3(0.035, 0.005, 0.027))
	_box(g.st(_mat("reflector")), Vector3(0.0, 0.0, -0.029), Vector3(0.02, 0.006, 0.002))
	return g.commit()
