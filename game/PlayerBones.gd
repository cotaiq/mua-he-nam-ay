extends RefCounted
# The player's skeleton is Meshy's own (assets/characters/player3, 24 bones, no
# fingers); the villagers keep the Quaternius one. Code shared by both asks for a
# bone by its old role name ("hand_r", "pelvis", "middle_01_l"...) through find(),
# and gets the Meshy bone when the skeleton carries the "bone_alias" meta (set by
# RealismCharacters._build_player3). A skeleton without it answers find_bone as is.
#
# Code that writes a whole bone basis from a convention (+Y along the bone, the knee
# and elbow hinge about +X, see BowAnimations) multiplies by fix() first: Meshy's
# bones point the same way but are rolled about their own axis (FIX, measured
# between the two rigs' T-poses, roll only). Delta rotations (FootIK, the carry pose,
# the bow's spine pitch) need no fix.

const ALIAS := {
	"pelvis": "Hips", "spine_01": "Spine02", "spine_02": "Spine01", "spine_03": "Spine",
	"neck_01": "neck", "Head": "Head",
	"clavicle_l": "LeftShoulder", "upperarm_l": "LeftArm", "lowerarm_l": "LeftForeArm", "hand_l": "LeftHand",
	"clavicle_r": "RightShoulder", "upperarm_r": "RightArm", "lowerarm_r": "RightForeArm", "hand_r": "RightHand",
	"thigh_l": "LeftUpLeg", "calf_l": "LeftLeg", "foot_l": "LeftFoot", "ball_l": "LeftToeBase",
	"thigh_r": "RightUpLeg", "calf_r": "RightLeg", "foot_r": "RightFoot", "ball_r": "RightToeBase",
	# no finger bones: points in the hand added by add_hand_points()
	"middle_01_l": "LeftPalm", "middle_02_l": "LeftFingers", "middle_03_l": "LeftFingerTip",
	"index_02_l": "LeftFingers", "ring_02_l": "LeftFingers",
	"middle_01_r": "RightPalm", "middle_02_r": "RightFingers", "middle_03_r": "RightFingerTip",
	"index_02_r": "RightFingers", "ring_02_r": "RightFingers",
}

const FIX := {
	"Hips": Quaternion(0.0, -0.00670, 0.0, 0.99998),
	"Spine02": Quaternion(0.0, -0.00670, 0.0, 0.99998),
	"Spine01": Quaternion(0.0, -0.00670, 0.0, 0.99998),
	"Spine": Quaternion(0.0, -0.01386, 0.0, 0.99990),
	"neck": Quaternion(0.0, -0.01386, 0.0, 0.99990),
	"Head": Quaternion(0.0, -0.02779, 0.0, 0.99961),
	"LeftArm": Quaternion(0.0, 0.11923, 0.0, 0.99287),
	"LeftForeArm": Quaternion(0.0, 0.27511, 0.0, 0.96141),
	"LeftHand": Quaternion(0.0, 0.27820, 0.0, 0.96052),
	"RightArm": Quaternion(0.0, -0.12939, 0.0, 0.99159),
	"RightForeArm": Quaternion(0.0, -0.23923, 0.0, 0.97096),
	"RightHand": Quaternion(0.0, -0.29021, 0.0, 0.95696),
	"LeftUpLeg": Quaternion(0.0, 0.05223, 0.0, 0.99864),
	"LeftLeg": Quaternion(0.0, 0.04972, 0.0, 0.99876),
	"LeftFoot": Quaternion(0.0, 0.29627, 0.0, 0.95510),
	"RightUpLeg": Quaternion(0.0, -0.04980, 0.0, 0.99876),
	"RightLeg": Quaternion(0.0, -0.05033, 0.0, 0.99873),
	"RightFoot": Quaternion(0.0, -0.32713, 0.0, 0.94498),
}

# The middle of each hand, inside the palm, in the hand bone's own frame: the
# centroid of the vertices skinned to it (7 cm on from the wrist), nudged to the
# palm side (-X on the right hand, +X on the left: the palms face down in the T-pose).
# A held handle passes through here.
const PALM := {"r": Vector3(-0.006, 0.068, 0.001), "l": Vector3(0.006, 0.074, 0.008)}

# metres along the hand bone (the child's hand is ~11 cm wrist to fingertip)
const HAND_POINTS := {"Palm": 0.045, "Fingers": 0.068, "FingerTip": 0.092}


static func find(skel: Skeleton3D, name: String) -> int:
	if skel == null:
		return -1
	if skel.has_meta("bone_alias"):
		return skel.find_bone(String(ALIAS.get(name, name)))
	return skel.find_bone(name)


static func is_meshy(skel: Skeleton3D) -> bool:
	return skel != null and skel.has_meta("bone_alias")


# The roll that turns a convention basis into this bone's own (identity on Quaternius).
static func fix(skel: Skeleton3D, bone: int) -> Basis:
	if not is_meshy(skel) or bone < 0:
		return Basis.IDENTITY
	return Basis(FIX.get(skel.get_bone_name(bone), Quaternion.IDENTITY))


# Marks a Meshy skeleton and adds the hand points (unskinned bones riding the hands)
# that the finger lookups (fist centre, bow grip, string nock, palm VFX) land on.
static func setup_meshy(skel: Skeleton3D) -> void:
	skel.set_meta("bone_alias", true)
	for side in ["Left", "Right"]:
		var hand := skel.find_bone(side + "Hand")
		if hand < 0:
			continue
		for key in HAND_POINTS:
			var nm: String = side + key
			if skel.find_bone(nm) >= 0:
				continue
			var b := skel.get_bone_count()
			skel.add_bone(nm)
			skel.set_bone_parent(b, hand)
			skel.set_bone_rest(b, Transform3D(Basis.IDENTITY, Vector3(0.0, float(HAND_POINTS[key]), 0.0)))
			skel.reset_bone_pose(b)


# Where a held handle sits in the hand ("r"/"l"), in that hand bone's frame.
static func palm(skel: Skeleton3D, side: String) -> Vector3:
	if is_meshy(skel):
		return PALM[side]
	return Vector3(0.0, 0.0, 0.0) # Quaternius: the tools were tuned on the wrist joint
