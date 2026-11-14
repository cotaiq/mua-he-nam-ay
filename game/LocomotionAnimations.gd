extends RefCounted
## Player-only variants of UAL's heavily leaning runs. Feet/pelvis keep their
## original tracks; only the lower-spine rotation is corrected in skeleton space.
const Pose = preload("res://game/life/activities/BowAnimations.gd").Pose
const K = preload("res://game/KameAnimations.gd")

static func build(skeleton: Skeleton3D, library: AnimationLibrary) -> void:
	for spec in [["Jog_Fwd", "Player_Jog", 12.0], ["Sprint", "Player_Sprint", 20.0]]:
		if not library.has_animation(spec[0]):
			continue
		var source := library.get_animation(spec[0])
		var clip: Animation = source.duplicate(true)
		var prefix := K._prefix(source)
		var spine := skeleton.find_bone("spine_01")
		var neck := skeleton.find_bone("neck_01")
		if spine < 0 or neck < 0:
			continue
		for track in range(clip.get_track_count() - 1, -1, -1):
			if clip.track_get_type(track) == Animation.TYPE_ROTATION_3D and str(clip.track_get_path(track)).ends_with(":spine_01"):
				clip.remove_track(track)
		var rotation := clip.add_track(Animation.TYPE_ROTATION_3D)
		clip.track_set_path(rotation, NodePath(prefix + ":spine_01"))
		var samples := maxi(2, ceili(source.length * 60.0))
		for i in samples + 1:
			var time := source.length * float(i) / samples
			var pose := Pose.new(skeleton)
			pose.sample(source, time, prefix)
			var trunk: Vector3 = pose.glob[neck].origin - pose.glob[spine].origin
			var lean := rad_to_deg(atan2(trunk.z, trunk.y))
			pose.rotate_global("spine_01", Vector3.RIGHT, -maxf(0.0, lean - float(spec[2])))
			clip.rotation_track_insert_key(rotation, time, pose.rot[spine])
		clip.loop_mode = Animation.LOOP_LINEAR
		library.add_animation(spec[1], clip)
