extends Node3D
# W1.5 S1 (ADR-04): the camera rig moved out of SceneRebuilder.gd as the first
# of the five "low-reference" slices. Shared state (cam_yaw, cam_pitch,
# cam_distance, ov_*, overview, dragging, fov_punch, free_cam, clouds,
# cam_shake, the camera node, the player, ...) stays on the game node and is
# reached through `game`; SceneRebuilder keeps same-name one-line forwarders
# for the entry points it still calls (_process -> _update_camera/_update_fov,
# the I key -> set_cam_angle). No expression was changed in the move.

var game  # SceneRebuilder.gd
const WeaponMeshes = preload("res://game/WeaponMeshes.gd")


func set_cam_angle(a: String) -> void:
	if not a in game.CAM_ANGLES:
		return
	if game.cam_angle == a:
		return
	game.cam_angle = a
	_cam_apply_visibility()


# The player's own model is hidden while the first-person eye is really in
# charge (his hat, hair and back would fill the view); it comes back for
# follow-cam overrides and the overview. Re-checked every frame from
# _update_camera, so starting to aim or mount the bike restores it at once.
func _cam_apply_visibility() -> void:
	var fp: bool = game.cam_angle == "first" and not game.overview and not _cam_forced_follow()
	if game.player_visual != null:
		game.player_visual.visible = not fp


# Aim (the bow over the shoulder), the bike, a school seat and the story
# cutscenes want their own camera: first person gives way while any runs.
func _cam_forced_follow() -> bool:
	# aim_source() is never null (it falls back to archery), so ask the bow
	# itself whether it is really up.
	var src = game.aim_source()
	if src != null and (src.aiming() or float(src.aim_blend) > 0.001):
		return true
	if game.bike != null and "riding_or_mounting" in game.bike and game.bike.riding_or_mounting():
		return true
	if game.school != null and "seated" in game.school and game.school.seated:
		return true
	if game.story_runner != null and game.story_runner.cutscene != null:
		return true
	return false


# The forward direction the FP eye looks: positive cam_pitch looks DOWN, the
# same sign as the follow boom (camera above at +sin(pitch), looking down).
func _fp_fwd() -> Vector3:
	return Vector3(sin(game.cam_yaw) * cos(game.cam_pitch), -sin(game.cam_pitch), cos(game.cam_yaw) * cos(game.cam_pitch))


func _update_camera(delta: float) -> void:
	if game.camera == null or game.player == null:
		return
	if (_fp_vm != null and (game.cam_angle != "first" or game.overview or not game.free_cam.is_empty() or _cam_forced_follow())) \
			or (_fp_body != null and (game.cam_angle != "first" or game.overview or not game.free_cam.is_empty() or _cam_forced_follow())):
		if _fp_vm != null:
			_fp_vm.visible = false
		if _fp_body != null:
			_fp_body.visible = false
	_cam_apply_visibility() # FP hides the player's own model, overrides show it
	if not game.free_cam.is_empty(): # capture tool: pinned camera
		game.camera.position = game.free_cam.pos
		game.camera.look_at(game.free_cam.look)
		_cam_fade_globals(false) # pinned captures: every leaf drawn
		return
	for cloud in game.clouds:
		cloud.visible = not game.overview
	if game.overview:
		var look := Vector3(-9.0, 4.0, -14.0)
		var cp := cos(game.ov_pitch)
		var desired := Vector3(look.x - sin(game.ov_yaw) * cp * game.ov_dist, look.y + sin(game.ov_pitch) * game.ov_dist, look.z - cos(game.ov_yaw) * cp * game.ov_dist)
		desired.y = maxf(24.0, desired.y)
		game.camera.position = game.camera.position.lerp(desired, minf(1.0, delta * 7.0))
		game.camera.look_at(look)
		_cam_fade_globals(false)
		return
	var target: Vector3 = game.player.position
	var fp_active: bool = game.cam_angle == "first" and not _cam_forced_follow()
	if fp_active:
		_update_camera_fp(delta, target)
		return
	var tracked_y := target.y if game.roll_left <= 0.0 else maxf(0.0, game._ground_height(target.x, target.z, target.y))
	var cp := cos(game.cam_pitch)
	var desired := Vector3(
		target.x - sin(game.cam_yaw) * cp * game.cam_distance,
		tracked_y + CAM_RISE + sin(game.cam_pitch) * game.cam_distance,
		target.z - cos(game.cam_yaw) * cp * game.cam_distance
	)
	desired.y = maxf(0.65, desired.y)
	var look := Vector3(target.x, tracked_y + 1.05, target.z)
	var aimed: Array = game._archery_camera(desired, look) # over the shoulder while the bow is up
	desired = aimed[0]
	look = aimed[1]
	if game.home != null and game.home.has_method("camera_clamp"):
		desired = game.home.camera_clamp(target, desired)
	desired = game._school_camera(target, desired)
	desired = game._cave_camera(look, desired)
	var follow_rate: float = 12.0
	if game._archery_free_look() or (game.aim_source() != null and game.aim_source().aim_blend > 0.05):
		follow_rate = 120.0
	elif game.dragging:
		follow_rate = 45.0
	var placed := _cam_resolve(delta, target, tracked_y, desired, follow_rate)
	game.camera.position = game._cave_camera(look, placed)
	_cam_look_at(look)
	if game.cam_shake > 0.001:
		game.camera.position += Vector3(randf_range(-1.0, 1.0), randf_range(-0.6, 0.6), randf_range(-1.0, 1.0)) * game.cam_shake * 0.32
	_cam_written = game.camera.position
	_cam_fade_globals(true)


# --- First person (cam_angle "first") ---
# The eye sits at the child's head, inside the collision capsule so a wall
# never eats the frame. The camera is placed in the same follow position it
# leaves in (no lerp through the model) and _cam_written is updated, or the
# next follow frame would think something else moved it and snap the boom.
func _update_camera_fp(delta: float, target: Vector3) -> void:
	var tracked_y := target.y if game.roll_left <= 0.0 else maxf(0.0, game._ground_height(target.x, target.z, target.y))
	var eye := Vector3(target.x, tracked_y + game.CAM_HEAD_Y * 0.92, target.z)
	# a child's steps: a small figure-8 bob that follows ground speed (walk is
	# gentle, a run bounces twice as fast), plus a touch of sway on strafing.
	# Airborne (jump, flight) keeps the bob but halves it.
	var hv := Vector3(game.player.velocity.x, 0.0, game.player.velocity.z).length()
	var on_floor: bool = game.player.is_on_floor() if game.player is CharacterBody3D else true
	var bob_k := clampf(hv / 6.5, 0.0, 1.0) * (1.0 if on_floor else 0.45)
	if bob_k > 0.02:
		_fp_bob += delta * (5.0 + 5.5 * bob_k)
	var bob_amp := 0.028 * bob_k
	var fwd2 := Vector3(sin(game.cam_yaw), 0.0, cos(game.cam_yaw))
	var right2 := Vector3(fwd2.z, 0.0, -fwd2.x)
	var vel2 := Vector3(game.player.velocity.x, 0.0, game.player.velocity.z)
	var strafe := vel2.dot(right2) / maxf(hv, 0.01)
	var eye_off := right2 * (cos(_fp_bob) * bob_amp * 0.8 + strafe * 0.012 * bob_k)
	eye_off.y = sin(_fp_bob * 2.0) * bob_amp
	eye += eye_off
	var look := eye + _fp_fwd() + eye_off * 0.35 # the gaze lags the bob a little
	game.camera.position = eye
	_cam_look_at(look)
	if game.cam_shake > 0.001:
		game.camera.position += Vector3(randf_range(-1.0, 1.0), randf_range(-0.6, 0.6), randf_range(-1.0, 1.0)) * game.cam_shake * 0.32
	_cam_written = game.camera.position
	_cam_ideal = game.camera.position # so a switch back to follow glides from here
	_cam_dist = -1.0
	_cam_lift = 0.0
	_fp_vm_sync()
	_fp_vm_update(delta, eye_off)
	_fp_body_update(delta, eye_off, bob_k)
	_cam_fade_globals(false) # the child's own model is hidden, nothing to dither


# --- Follow-camera collision (wave 4 camera fix) ---
# The orbit/clamp chain above gives the ideal spot; it's smoothed in
# _cam_ideal (the old camera.position lerp), then the boom from the player's
# head to it is (1) tilted up when it would dip into the ground (_ground_height
# along the boom), (2) shortened to the first solid thing a 0.25 m sphere hits
# (terrain, cave rock, walls; not the player, the bike or thin props), pulled
# in fast and eased back out, and (3) kept 0.5 m over the ground at its foot.
const CAM_PROBE_R := 0.25 # sphere swept from the head to the camera
const CAM_MARGIN := 0.1 # kept between the swept sphere's stop and the camera
const CAM_MIN_DIST := 0.45 # closest the camera comes to the head
const CAM_GROUND_CLEAR := 0.5 # over _ground_height / the collider below it
const CAM_HEAD_Y := 1.25 # the boom's pivot above the player's feet (kept here: CheckTerrain reads scene.CAM_HEAD_Y; CameraRig uses game.CAM_HEAD_Y)
const CAM_RISE := 1.75 # the follow camera's height over the feet before the pitch lift
const CAM_EASE_OUT := 3.0 # 1/s: easing back out once the view clears
const CAM_SNAP_STEP := 1.8 # m per 60 Hz tick the boom may shorten: fast, yet under Realism.GI_JUMP_M
const CAM_LIFT_MAX := 1.0 # radians the boom may be tilted up by the ground
const CAM_LIFT_UP := 14.0 # 1/s: tilting up
const CAM_LIFT_DOWN := 2.0 # 1/s: settling back down
const CAM_SMALL_M := 1.2 # colliders narrower than this (trunks, posts, crates) don't push the camera
var _cam_ideal := Vector3.INF # smoothed, unobstructed camera spot
var _cam_written := Vector3.INF # what this code last wrote to camera.position (to spot outside moves)
var _cam_dist := -1.0 # current (filtered) boom length; -1 = unset
var _cam_lift := 0.0 # current (filtered) up-tilt of the boom
var _cam_sphere: SphereShape3D = null
var _cam_small_cache := {} # shape instance id -> bool
var _fp_bob := 0.0 # first-person head-bob phase, advanced by ground speed
var _fp_vm: Node3D = null # first-person viewmodel: the equipped tool at the corner of the eye
var _fp_vm_id := ""
var _fp_vm_kick := 0.0 # swing feedback: the viewmodel lunges and dips on a hit
var _fp_obstruction := 0.0 # near-wall obstruction: weapon retracts and tilts up
var _fp_body: Node3D = null # first-person body: the arms and shoes under the eye
var _fp_feet: Array = []
var _fp_arm_l: Node3D = null
var _fp_arm_r: Node3D = null


# The child's own arms, seen from inside the head: two forearms and hands
# held naturally in front in the lower third of the view, bobbing with the stride.
func _build_fp_arm(_side: float) -> Node3D:
	return null


func _fp_body_ensure() -> void:
	if _fp_body != null:
		_fp_body.visible = false
	return


func _fp_body_update(_delta: float, _eye_off: Vector3, _bob_k: float) -> void:
	if _fp_body != null:
		_fp_body.visible = false
	return


func _apply_vm_render_priority(node: Node) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.material_override != null and mi.material_override is BaseMaterial3D:
			var mat: BaseMaterial3D = mi.material_override.duplicate()
			mat.render_priority = 10
			mi.material_override = mat
		elif mi.mesh != null:
			for i in mi.mesh.get_surface_count():
				var mat = mi.get_surface_override_material(i)
				if mat == null:
					mat = mi.mesh.surface_get_material(i)
				if mat != null and mat is BaseMaterial3D:
					var dup: BaseMaterial3D = mat.duplicate()
					dup.render_priority = 10
					mi.set_surface_override_material(i, dup)
	for c in node.get_children():
		_apply_vm_render_priority(c)


# The tool in hand, seen from the child's own eyes: a small mesh parented to
# the camera, bobbing with the head and kicking forward on a swing. Hidden in
# the follow cam, the overview and whenever a task forces the boom.
func _fp_vm_sync() -> void:
	if game.camera == null:
		return
	var id := ""
	if game.equipped != "" and game.equipped != "tay_khong":
		id = game.equipped
	elif game.held_stick != null and is_instance_valid(game.held_stick) and game.held_stick.visible:
		id = "gay"
	if _fp_vm == null:
		_fp_vm = Node3D.new()
		_fp_vm.name = "FpViewmodel"
		game.camera.add_child(_fp_vm)
	if id != _fp_vm_id:
		_fp_vm_id = id
		for c in _fp_vm.get_children():
			c.queue_free()
		if id != "":
			var node: Node3D = WeaponMeshes.bamboo_staff() if id == "gay" else game._build_held_tool(id)
			if node != null:
				node.rotation_degrees = Vector3(-28.0, 0.0, -9.0) # shaft up and a little across
				_apply_vm_render_priority(node)
				_fp_vm.add_child(node)
			else:
				_fp_vm_id = ""
	_fp_vm.visible = _fp_vm_id != ""


func _fp_vm_update(delta: float, eye_off: Vector3) -> void:
	if _fp_vm == null or not _fp_vm.visible:
		return
	_fp_vm_kick = maxf(0.0, _fp_vm_kick - delta * 5.0)
	var vk := _fp_vm_kick * _fp_vm_kick

	# Physics obstruction raycast probe: check if wall/vehicle/prop is right in front
	var target_obs := 0.0
	if game.camera != null and game.player != null and is_inside_tree() and get_world_3d() != null:
		var space := get_world_3d().direct_space_state
		if space != null:
			var cam_xf: Transform3D = game.camera.global_transform
			var ray_start := cam_xf.origin + cam_xf.basis.x * 0.16 - cam_xf.basis.y * 0.08
			var probe_dist := 1.25
			var ray_end := ray_start - cam_xf.basis.z * probe_dist
			var q := PhysicsRayQueryParameters3D.create(ray_start, ray_end)
			var mask: int = game.player.collision_mask | (1 << 11) # include world colliders, props, and vehicle layer
			q.collision_mask = mask
			q.exclude = [game.player.get_rid()]
			var hit := space.intersect_ray(q)
			if not hit.is_empty():
				var hit_dist: float = ray_start.distance_to(hit.position)
				target_obs = clampf((probe_dist - hit_dist) / (probe_dist - 0.25), 0.0, 1.0)

	_fp_obstruction = lerpf(_fp_obstruction, target_obs, minf(1.0, delta * 14.0))
	var obs := _fp_obstruction

	# When obstructed by an object/vehicle, retract tool back towards chest and tilt tip upwards
	var base_pos := Vector3(0.36 + eye_off.x * 0.55 - obs * 0.12, -0.4 + eye_off.y * 0.55 - obs * 0.16, -0.72 + vk * 0.09 + obs * 0.52)
	_fp_vm.position = base_pos
	_fp_vm.rotation_degrees = Vector3(-28.0 + vk * 22.0 + obs * 58.0, -9.0 + eye_off.x * 30.0 + obs * 18.0, -obs * 15.0)


func _cam_mask() -> int:
	return 1 | preload("res://RealismMountains.gd").TERRAIN_LAYER | preload("res://game/mountain/Cave.gd").CAVE_LAYER


func _cam_exclude() -> Array[RID]:
	var ex: Array[RID] = []
	if game.player != null:
		ex.append(game.player.get_rid())
	if game.bike != null and "body" in game.bike and game.bike.body != null:
		ex.append(game.bike.body.get_rid())
	return ex


# Pivot: the player's head, lowered if a low ceiling (cave, tree branch) is
# right over it so the sweep never starts inside rock.
func _cam_pivot(target: Vector3, tracked_y: float) -> Vector3:
	var base := Vector3(target.x, tracked_y + 0.6, target.z)
	var head := Vector3(target.x, tracked_y + game.CAM_HEAD_Y, target.z)
	var f := _cam_sweep(base, head, _cam_exclude())
	return base.lerp(head, f)


# Fraction of from->to a CAM_PROBE_R sphere travels before touching a
# collider that counts (thin props are skipped and the sweep retried).
func _cam_sweep(from: Vector3, to: Vector3, exclude: Array[RID]) -> float:
	if not is_inside_tree() or from.distance_squared_to(to) < 1e-6:
		return 1.0
	if _cam_sphere == null:
		_cam_sphere = SphereShape3D.new()
		_cam_sphere.radius = CAM_PROBE_R
	var space := get_world_3d().direct_space_state
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = _cam_sphere
	q.collision_mask = _cam_mask()
	q.exclude = exclude
	for i in 6:
		q.transform = Transform3D(Basis.IDENTITY, from)
		q.motion = to - from
		var r := space.cast_motion(q)
		if r.is_empty() or r[1] >= 1.0:
			return 1.0
		q.transform = Transform3D(Basis.IDENTITY, from + (to - from) * r[1])
		q.motion = Vector3.ZERO
		var info := space.get_rest_info(q)
		if info.is_empty() or not _cam_ignored(info):
			return r[0]
		var ex: Array[RID] = q.exclude
		ex.append(info.rid)
		q.exclude = ex
	return 1.0


# Thin or moving things the camera may pass: characters and animals, and any
# static shape whose footprint is under CAM_SMALL_M (trunks, posts, crates).
func _cam_ignored(info: Dictionary) -> bool:
	var obj := instance_from_id(int(info.get("collider_id", 0)))
	if obj == null:
		return false
	if obj is CharacterBody3D or obj is RigidBody3D:
		return true
	if not (obj is CollisionObject3D):
		return false
	var co: CollisionObject3D = obj
	var owner_id := co.shape_find_owner(int(info.get("shape", 0)))
	var cs := co.shape_owner_get_owner(owner_id) as Node3D
	var shape: Shape3D = co.shape_owner_get_shape(owner_id, 0) if co.shape_owner_get_shape_count(owner_id) > 0 else null
	if shape == null or cs == null:
		return false
	var key := "%d:%s" % [shape.get_instance_id(), str(cs.global_basis.get_scale().snapped(Vector3.ONE * 0.01))]
	if _cam_small_cache.has(key):
		return _cam_small_cache[key]
	var small := false
	var sc: Vector3 = cs.global_basis.get_scale()
	if shape is BoxShape3D:
		var size: Vector3 = (shape as BoxShape3D).size
		small = maxf(size.x * sc.x, size.z * sc.z) < CAM_SMALL_M
	elif shape is CylinderShape3D:
		small = (shape as CylinderShape3D).radius * 2.0 * maxf(sc.x, sc.z) < CAM_SMALL_M
	elif shape is CapsuleShape3D:
		small = (shape as CapsuleShape3D).radius * 2.0 * maxf(sc.x, sc.z) < CAM_SMALL_M
	elif shape is SphereShape3D:
		small = (shape as SphereShape3D).radius * 2.0 * maxf(sc.x, sc.z) < CAM_SMALL_M
	elif shape is ConvexPolygonShape3D:
		var box := AABB()
		var pts: PackedVector3Array = (shape as ConvexPolygonShape3D).points
		if pts.size() > 0:
			box = AABB(pts[0], Vector3.ZERO)
			for p in pts:
				box = box.expand(p)
		small = maxf(box.size.x * sc.x, box.size.z * sc.z) < CAM_SMALL_M
	_cam_small_cache[key] = small
	return small


# A roof or rock straight over the head: indoors, the cave, under a bridge.
# There the map's ground (_ground_height) isn't what's under the camera, so
# only real colliders keep it clear.
func _cam_enclosed(pivot: Vector3) -> bool:
	if not is_inside_tree():
		return false
	var q := PhysicsRayQueryParameters3D.create(pivot, pivot + Vector3(0.0, 7.0, 0.0), _cam_mask())
	q.exclude = _cam_exclude()
	return not get_world_3d().direct_space_state.intersect_ray(q).is_empty()


# Boom direction tilted up by `lift` radians (elevation capped short of
# straight overhead, where look_at degenerates).
func _cam_tilt(dir: Vector3, lift: float) -> Vector3:
	var h := Vector2(dir.x, dir.z)
	if lift <= 0.0 or h.length() < 1e-4:
		return dir
	var e := minf(asin(clampf(dir.y, -1.0, 1.0)) + lift, 1.4)
	h = h.normalized() * cos(e)
	return Vector3(h.x, sin(e), h.y)


# The smallest up-tilt that keeps points along the boom (40/70/100 %) at
# least CAM_GROUND_CLEAR over the ground: "raise the pitch instead of going
# through the hill". Bisection keeps it continuous (no stepping jitter).
func _cam_lift_needed(pivot: Vector3, dir: Vector3, dist: float) -> float:
	if _cam_boom_clear(pivot, dir, dist):
		return 0.0
	if not _cam_boom_clear(pivot, _cam_tilt(dir, CAM_LIFT_MAX), dist):
		return CAM_LIFT_MAX
	var lo := 0.0
	var hi := CAM_LIFT_MAX
	for i in 7:
		var mid := (lo + hi) * 0.5
		if _cam_boom_clear(pivot, _cam_tilt(dir, mid), dist):
			hi = mid
		else:
			lo = mid
	return hi


func _cam_boom_clear(pivot: Vector3, dir: Vector3, dist: float) -> bool:
	for t in [0.4, 0.7, 1.0]:
		var p: Vector3 = pivot + dir * dist * t
		if p.y < game._ground_height(p.x, p.z, p.y) + CAM_GROUND_CLEAR:
			return false
	return true


# Where the camera goes this frame: see the block comment above.
const CAM_JUMP := 40.0 # m between the camera's glide point and where it should be: a teleport, snap
var _cam_jumped := false # notify_teleport: the next camera frame may snap


func _cam_resolve(delta: float, target: Vector3, tracked_y: float, desired: Vector3, follow_rate: float) -> Vector3:
	# something else moved the camera (capture tools, a pinned view ending):
	# glide on from there, as the old lerp did
	if _cam_ideal == Vector3.INF or game.camera.position.distance_to(_cam_written) > 0.001:
		_cam_ideal = game.camera.position
		_cam_dist = -1.0
		_cam_lift = 0.0
	if _cam_jumped and _cam_ideal.distance_to(desired) > CAM_JUMP:
		# a teleport: be there at once (gliding in from a kilometre away also
		# swept the collision probe across the whole map, a 100+ ms frame)
		_cam_ideal = desired
		_cam_dist = -1.0
		_cam_lift = 0.0
	_cam_jumped = false
	if follow_rate >= 100.0:
		_cam_ideal = desired
	else:
		_cam_ideal = _cam_ideal.lerp(desired, minf(1.0, delta * follow_rate))
	if game.school != null and "seated" in game.school and game.school.seated:
		return _cam_ideal # the lesson's fixed over-the-shoulder view
	var pivot := _cam_pivot(target, tracked_y)
	var off := _cam_ideal - pivot
	var want := off.length()
	if want < 0.05:
		return _cam_ideal
	var dir := off / want
	var enclosed := _cam_enclosed(pivot)
	var aim: float = float(game.aim_source().aim_blend) if game.aim_source() != null else 0.0
	var need := 0.0 if enclosed else _cam_lift_needed(pivot, dir, want) * (1.0 - aim)
	var rate := CAM_LIFT_UP if need > _cam_lift else CAM_LIFT_DOWN
	_cam_lift = lerpf(_cam_lift, need, 1.0 - exp(-rate * delta))
	dir = _cam_tilt(dir, _cam_lift)
	var free := want * _cam_sweep(pivot, pivot + dir * want, _cam_exclude())
	var limit := want
	if free < want - 0.001:
		limit = clampf(free - CAM_MARGIN, minf(free, CAM_MIN_DIST), want)
	if _cam_dist < 0.0:
		_cam_dist = limit
	elif limit < _cam_dist:
		# in fast (no lerp), but in steps under the SDFGI guard's jump
		_cam_dist = maxf(limit, _cam_dist - CAM_SNAP_STEP * minf(1.0, delta * 60.0))
		if _cam_dist > free:
			# a step would still leave it behind the hit (a fast orbit swinging
			# into a slope): never film the inside of the hill, go there now;
			# a step over Realism.GI_JUMP_M just pauses SDFGI for a moment
			_cam_dist = limit
	else:
		# back out smoothly; converging from below, it never overshoots the
		# hit, so hit/no-hit frames can't make it oscillate
		_cam_dist = lerpf(_cam_dist, limit, 1.0 - exp(-CAM_EASE_OUT * delta))
	var pos := pivot + dir * _cam_dist
	pos = _cam_clear_ground(pos, enclosed)
	game.cam_debug = {"pivot": pivot, "want": want, "free": free, "dist": _cam_dist, "lift": _cam_lift, "enclosed": enclosed}
	return pos


# At least CAM_GROUND_CLEAR over the ground at the camera's own XZ: the map
# ground outdoors, and whatever collider is just under it anywhere (capped by
# what's just over it, so a low cave roof wins over the floor).
func _cam_clear_ground(pos: Vector3, enclosed: bool) -> Vector3:
	if not enclosed:
		pos.y = maxf(pos.y, game._ground_height(pos.x, pos.z, pos.y) + CAM_GROUND_CLEAR)
	if not is_inside_tree():
		return pos
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(pos + Vector3(0.0, 0.05, 0.0), pos - Vector3(0.0, CAM_GROUND_CLEAR, 0.0), _cam_mask())
	q.exclude = _cam_exclude()
	var down := space.intersect_ray(q)
	if down.is_empty():
		return pos
	var push: float = down.position.y + CAM_GROUND_CLEAR - pos.y
	var qu := PhysicsRayQueryParameters3D.create(pos, pos + Vector3(0.0, push + CAM_PROBE_R, 0.0), _cam_mask())
	qu.exclude = q.exclude
	var up := space.intersect_ray(qu)
	if not up.is_empty():
		push = minf(push, maxf(0.0, up.position.y - CAM_PROBE_R - pos.y))
	pos.y += maxf(0.0, push)
	return pos


# Feeds shaders/cam_fade.gdshaderinc (project [shader_globals]): leaf cards
# near the camera or on the camera -> head line dither out so the player
# stays visible through a tree crown. Off for pinned captures and overview.
var _cam_fade_was_on := false


func _cam_fade_globals(on: bool) -> void:
	if not on:
		if _cam_fade_was_on:
			RenderingServer.global_shader_parameter_set("cam_fade_on", 0.0)
			_cam_fade_was_on = false
		return
	RenderingServer.global_shader_parameter_set("cam_fade_eye", game.camera.global_position)
	RenderingServer.global_shader_parameter_set("cam_fade_head", game.player.global_position + Vector3(0.0, game.CAM_HEAD_Y, 0.0))
	if not _cam_fade_was_on:
		RenderingServer.global_shader_parameter_set("cam_fade_on", 1.0)
		_cam_fade_was_on = true


# look_at, safe when the camera sits on (or straight over) the look point.
func _cam_look_at(look: Vector3) -> void:
	var to: Vector3 = look - game.camera.position
	if to.length_squared() < 1e-4:
		return
	var up := Vector3.UP if absf(to.normalized().y) < 0.999 else Vector3.FORWARD
	game.camera.look_at(look, up)


func _update_fov(delta: float) -> void:
	if game.camera == null:
		return
	var base_fov: float = game.CAM_FOV + game._archery_fov() # the bow's aim zoom (3b Task 5)
	if game.fov_punch > 0.01:
		game.fov_punch *= exp(-delta / 0.2)
		game.camera.fov = base_fov + game.fov_punch
	elif game.camera.fov != base_fov:
		game.fov_punch = 0.0
		game.camera.fov = base_fov
