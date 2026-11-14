extends SkeletonModifier3D
# A kick on top of whatever clip is playing (the field kids,
# game/life/FootballField.gd): the right thigh swings back, then through
# and up, the knee bending on the backswing and snapping straight through
# the ball. kick() starts one; it is over in DURATION s.

const DURATION := 0.42
var _t := -1.0
var _thigh := -1
var _calf := -1


func kick() -> void:
	_t = 0.0


func _process_modification_with_delta(delta: float) -> void:
	if _t < 0.0:
		return
	var skel := get_skeleton()
	if skel == null:
		return
	if _thigh < 0:
		_thigh = skel.find_bone("thigh_r")
		_calf = skel.find_bone("calf_r")
		if _thigh < 0 or _calf < 0:
			_t = -1.0
			return
	_t += delta
	var f := _t / DURATION
	if f >= 1.0:
		_t = -1.0
		return
	# swing (skeleton space, about its x axis = the body's left): + back, - forward
	var back := sin(clampf(f / 0.4, 0.0, 1.0) * PI * 0.5)
	var through := smoothstep(0.35, 0.7, f)
	var settle := smoothstep(0.7, 1.0, f)
	var swing := (0.55 * back - 1.45 * through) * (1.0 - settle)
	var knee := (0.9 * back * (1.0 - through)) * (1.0 - settle)
	var g := skel.get_bone_global_pose(_thigh)
	g.basis = Basis(Vector3.RIGHT, swing) * g.basis
	skel.set_bone_global_pose(_thigh, g)
	# the knee: the foot comes up behind on the backswing (the calf's global
	# pose is read after the thigh moved, so it already follows it)
	var cg := skel.get_bone_global_pose(_calf)
	cg.basis = Basis(Vector3.RIGHT, knee) * cg.basis
	skel.set_bone_global_pose(_calf, cg)
