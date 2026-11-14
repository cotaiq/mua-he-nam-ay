extends "res://tests/TestCase.gd"
# RealismCharacters: a pupil reads as a ~10-year-old (proportions measured on the built
# body, not on a picture) and "soft" / "old" grown-ups lose the base body's muscle
# relief. The pictures are tools/CaptureChildren.gd -> artifacts/children/.

const BowAnimations = preload("res://game/life/activities/BowAnimations.gd")
const RC = preload("res://RealismCharacters.gd")


class FakeRealism:
	extends RefCounted
	var albedo_layers = null
	var pack_layers = null

	func _adjust(c: Color, _s: float, _v: float) -> Color:
		return c


var _rc = null
var _made: Array[Node3D] = []


func _chars():
	if _rc == null:
		_rc = RC.new(FakeRealism.new())
	return _rc


func _build(child: bool, outfit: Dictionary = {}) -> Dictionary:
	var body := Node3D.new()
	var leg := Node3D.new()
	leg.name = "T_Leg_L"
	leg.position.y = 0.4
	body.add_child(leg)
	var torso := Node3D.new()
	body.add_child(torso)
	var arm := Node3D.new()
	arm.name = "T_Arm_L"
	torso.add_child(arm)
	_made.append(body)
	var o := outfit.duplicate()
	o["npc"] = "" # the Quaternius pipeline (the Meshy villagers have their own looks)
	var info: Dictionary = _chars().build(body, child, 3, o)
	return info


func _free_all() -> void:
	for b in _made:
		b.free()
	_made.clear()


func _body_mesh(info: Dictionary) -> MeshInstance3D:
	for c in (info.skeleton as Skeleton3D).get_children():
		if c is MeshInstance3D and c.mesh != null and c.mesh.get_aabb().size.y > 1.0:
			return c
	return null


# Facts of a built body in metres: stature, hip (thigh joint) height, shoulder
# half width, head height, mean radius of the upper arm and of the thigh, the
# spread of the upper arm's radius (relief) and the head's forward offset.
func _measure(info: Dictionary) -> Dictionary:
	var sk: Skeleton3D = info.skeleton
	var s: float = info.scale
	var mesh := _body_mesh(info).mesh as ArrayMesh
	var aabb := mesh.get_aabb()
	var arrays := mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
	var per := bones.size() / verts.size()
	var head := sk.find_bone("Head")
	var head_lo := INF
	var head_hi := -INF
	var limbs := {
		"upperarm_l": [sk.get_bone_global_rest(sk.find_bone("upperarm_l")).origin, sk.get_bone_global_rest(sk.find_bone("lowerarm_l")).origin],
		"thigh_l": [sk.get_bone_global_rest(sk.find_bone("thigh_l")).origin, sk.get_bone_global_rest(sk.find_bone("calf_l")).origin],
	}
	var radii := {"upperarm_l": [], "thigh_l": []}
	for v in verts.size():
		var best := 0.0
		var best_b := -1
		for k in per:
			if weights[v * per + k] > best:
				best = weights[v * per + k]
				best_b = bones[v * per + k]
		if best < 0.7:
			continue
		if best_b == head:
			head_lo = minf(head_lo, verts[v].y)
			head_hi = maxf(head_hi, verts[v].y)
		var nm := sk.get_bone_name(best_b)
		if limbs.has(nm):
			var seg: Array = limbs[nm]
			var t := clampf((verts[v] - seg[0]).dot(seg[1] - seg[0]) / (seg[1] - seg[0]).length_squared(), 0.0, 1.0)
			# the middle of the bone only, away from the joints
			if t > 0.25 and t < 0.75:
				radii[nm].append((verts[v] - (seg[0] + (seg[1] - seg[0]) * t)).length())
	var out := {
		"stature": aabb.size.y * s,
		"hip": sk.get_bone_global_rest(sk.find_bone("thigh_l")).origin.y * s,
		"shoulder": absf(sk.get_bone_global_rest(sk.find_bone("upperarm_l")).origin.x) * s,
		"head": (head_hi - head_lo) * s,
		"lean": (sk.get_bone_global_rest(head).origin.z - sk.get_bone_global_rest(sk.find_bone("pelvis")).origin.z) * s,
	}
	for nm in radii:
		var arr: Array = radii[nm]
		var mean := 0.0
		for r in arr:
			mean += float(r)
		mean /= maxf(arr.size(), 1)
		var dev := 0.0
		for r in arr:
			dev += (float(r) - mean) * (float(r) - mean)
		out[nm + "_r"] = mean * s
		out[nm + "_cv"] = sqrt(dev / maxf(arr.size(), 1)) / maxf(mean, 0.0001)
	return out


func test_child_proportions_read_as_a_ten_year_old() -> void:
	var kid := _build(true)
	var man := _build(false, {"female": false})
	check(not kid.is_empty() and not man.is_empty(), "both bodies build")
	if kid.is_empty() or man.is_empty():
		_free_all()
		return
	var k := _measure(kid)
	var m := _measure(man)
	print("child ", k)
	print("adult ", m)
	check(k.stature > 1.15 and k.stature < 1.42, "a pupil stands about 1.3 m (%.2f)" % k.stature)
	check(m.stature > 1.6, "a grown man is taller (%.2f)" % m.stature)
	check(k.head / k.stature > 0.135, "the head is about a sixth of the height (%.3f)" % (k.head / k.stature))
	check(k.head / k.stature > m.head / m.stature * 1.12, "and relatively bigger than a man's (%.3f vs %.3f)" % [k.head / k.stature, m.head / m.stature])
	check(k.hip / k.stature < m.hip / m.stature * 0.95, "legs are shorter against the body (%.3f vs %.3f)" % [k.hip / k.stature, m.hip / m.stature])
	check(k.shoulder / k.stature < m.shoulder / m.stature * 0.88, "shoulders are narrower (%.3f vs %.3f)" % [k.shoulder / k.stature, m.shoulder / m.stature])
	check(k.upperarm_l_r / k.stature < m.upperarm_l_r / m.stature * 0.85, "arms are thinner (%.4f vs %.4f)" % [k.upperarm_l_r / k.stature, m.upperarm_l_r / m.stature])
	check(k.thigh_l_r / k.stature < m.thigh_l_r / m.stature * 0.9, "thighs are thinner (%.4f vs %.4f)" % [k.thigh_l_r / k.stature, m.thigh_l_r / m.stature])
	check(k.upperarm_l_cv < m.upperarm_l_cv * 0.7, "no biceps relief: the arm is round (%.3f vs %.3f)" % [k.upperarm_l_cv, m.upperarm_l_cv])
	_free_all()


func test_soft_adult_loses_muscle_relief_and_old_leans() -> void:
	var plain := _build(false, {"female": false})
	var soft := _build(false, {"female": false, "soft": true})
	var old := _build(false, {"female": false, "soft": true, "age": "old"})
	if plain.is_empty() or soft.is_empty() or old.is_empty():
		check(false, "adult bodies build")
		_free_all()
		return
	var p := _measure(plain)
	var s := _measure(soft)
	var o := _measure(old)
	print("soft ", s, " old ", o)
	check(s.upperarm_l_cv < p.upperarm_l_cv * 0.7, "a soft adult's arm is rounder (%.3f vs %.3f)" % [s.upperarm_l_cv, p.upperarm_l_cv])
	check(s.upperarm_l_r < p.upperarm_l_r * 0.95, "and slimmer (%.4f vs %.4f)" % [s.upperarm_l_r, p.upperarm_l_r])
	check(s.shoulder < p.shoulder * 0.92, "and not so broad in the shoulder (%.3f vs %.3f)" % [s.shoulder, p.shoulder])
	check(absf(s.stature - p.stature) < 0.03, "soft does not change the height (%.2f vs %.2f)" % [s.stature, p.stature])
	check(o.lean > p.lean + 0.05, "an old back leans forward (%.3f vs %.3f)" % [o.lean, p.lean])
	check(absf(s.lean - p.lean) < 0.01, "a soft adult stands straight (%.3f vs %.3f)" % [s.lean, p.lean])
	_free_all()


func test_reshaped_frames_keep_the_clips_on_the_ground() -> void:
	# The clips rescale the pelvis by the skeleton's own height, so with shorter legs
	# (or the same legs) the foot stays at its rest height in the Idle pose.
	for spec in [[true, {}], [false, {"soft": true, "age": "old"}], [false, {}]]:
		var info := _build(spec[0], spec[1])
		if info.is_empty():
			check(false, "body builds for %s" % str(spec))
			continue
		var sk: Skeleton3D = info.skeleton
		var anim: AnimationPlayer = info.anim
		var idle := anim.get_animation("Idle")
		var ball := sk.find_bone("ball_l")
		var pose := BowAnimations.sample_globals(sk, idle, 0.0)
		var rest_y := sk.get_bone_global_rest(ball).origin.y
		var s: float = info.scale
		check(absf(pose[ball].origin.y - rest_y) * s < 0.04, "%s: the Idle foot is on the ground (off by %.3f m)" % [str(spec), absf(pose[ball].origin.y - rest_y) * s])
		for clip in ["Walk", "Jog_Fwd", "Sitting_Idle", "Bow_Hold"]:
			check(anim.has_animation(clip), "%s has the %s clip" % [str(spec), clip])
	_free_all()


func test_child_meshes_are_shared_between_builds() -> void:
	# the reshape is done once per source mesh: a second pupil reuses it
	var a := _build(true)
	var cached: int = _chars()._fitted.size()
	var b := _build(true)
	check(cached > 0, "the reshaped meshes are cached (%d)" % cached)
	check(_chars()._fitted.size() == cached, "a second pupil adds none (%d vs %d)" % [_chars()._fitted.size(), cached])
	check(not a.is_empty() and not b.is_empty(), "both build")
	_free_all()
