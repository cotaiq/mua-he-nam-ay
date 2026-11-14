extends RefCounted
# Swaps every chibi character rig for a Quaternius Universal Base Character
# (CC0) driven by the Universal Animation Library. The outfit (shirt, sleeve
# length, trousers/shorts, shoes, hair colour, red scarf) is read from the
# source meshes and painted onto the body by bone region; conical hats and
# school bags are re-attached to the new skeleton.

const ROOT := "res://assets/thirdparty/quaternius/"
# Head bone scale for pupils: a child's head is ~1/6 of their height.
const CHILD_HEAD := 1.36
const CHILD_HEAD_DROP := 0.03 # bind-space metres: the head sits lower on the shoulders
# Child frame (mesh + skeleton rest reshaped together in bind space, see _fit_frame):
# the pupil keeps 87% of the adult leg length, 72% of the shoulder width and 88% of
# the arm length; an old person leans forward by LEAN metres at the head.
const CHILD_FRAME := {"key": "C", "leg": 0.87, "shoulder": 0.72, "arm": 0.88, "lean": 0.0}
# Soft adults (outfit "soft"): a less broad shoulder girdle; "age": "old" adds the lean.
# A chubby child (outfit "build": "chubby"): the same, with the shoulder girdle left broader so the
# fuller trunk does not swallow the arms.
const CHUBBY_FRAME := {"key": "CC", "leg": 0.87, "shoulder": 0.95, "arm": 0.88, "lean": 0.0}
const SOFT_FRAME := {"key": "S", "leg": 1.0, "shoulder": 0.82, "arm": 0.97, "lean": 0.0}
const OLD_FRAME := {"key": "O", "leg": 1.0, "shoulder": 0.82, "arm": 0.97, "lean": 0.11}
# The male base body in bind space (T-pose, metres): ankle and hip joint heights.
const ANKLE_Y := 0.09
const HIP_Y := 0.97
const SOFT_K := 1.0 # how far a "soft" adult's muscle relief is smoothed away
# The player: a textured model made from the reference picture (image-to-3D,
# tools/gen_boy_trellis.py), rigged in Blender to this same Quaternius skeleton
# (artifacts/blender/boy_ai.blend: joints moved into the body, every bone's
# orientation kept, so the UAL clips play on it). 1.3 m tall, feet at 0.
const AI_BOY := "res://assets/characters/scholar/scholar_rig.glb"
# The player (2026-10-17): Meshy model, Meshy skeleton and only Meshy clips, built by
# tools/player3/build_player.py; player3.json lists the looping clips
const PLAYER3 := "res://assets/characters/player3/player3.glb"
const PlayerBones = preload("res://game/PlayerBones.gd")
const PLAYER_ANIMS := "res://assets/characters/scholar/scholar_anims.glb"
# Clips made from video with Motion2MixamoRig, retargeted by tools/boy/meshy_retarget.py --map=mixamo
const PLAYER_MOCAP := "res://assets/characters/scholar/scholar_mocap.glb"
# Meshy villagers (tools/boy/npc_build.py): 1.3 m in bind space, scaled to these heights
const NPC_DIR := "res://assets/characters/npc/"
const NPC_HEIGHT := {"girl_school": 1.28, "boy_chubby": 1.32, "girl_home": 1.28, "boy_home": 1.3,
	"mother": 1.56, "grandma": 1.48, "elder": 1.62, "old_man": 1.6, "farmer_m": 1.66, "farmer_w": 1.56,
	"seller": 1.55, "teacher": 1.58, "police": 1.7, "ranger": 1.68, "town_m": 1.68, "town_w": 1.58, "thief": 1.66,
	"camera_man": 1.75}
const CLIP_FALLBACK := {"Fly_Fwd": "Swim_Fwd", "Fly_Idle": "Swim_Idle", "Sword_Idle": "Idle", "Jog_Fwd": "Player_Jog", "Sprint": "Player_Sprint", "Swim": "Swim_Fwd"}
const LOOPS := ["Fly_Fwd", "Fly_Idle", "Idle", "Walk", "Walk_Formal", "Jog_Fwd", "Sprint", "Swim_Fwd", "Swim_Idle", "Crouch_Idle", "Crouch_Fwd", "Idle_Talking", "Fixing_Kneeling", "Sitting_Idle", "Spell_Simple_Idle", "Sword_Idle", "Dance", "Driving", "Idle_Torch", "Push"]

var realism
var models := {}
var libraries := {}
var hair_scenes := {}
var person_shader: Shader
var _fitted := {} # source mesh id + frame key -> reshaped mesh (and skin)


func _init(owner) -> void:
	realism = owner
	person_shader = load("res://shaders/realism_person.gdshader")


func _model(female: bool) -> PackedScene:
	var key := "Female" if female else "Male"
	if not models.has(key):
		models[key] = load(ROOT + "characters/Superhero_%s_FullBody.gltf" % key)
	return models[key]


# Loads glb_path, rescales its TYPE_POSITION_3D tracks from that file's own
# pelvis rest position to skeleton's proportions, and adds every clip not
# already present in lib. loop_test(name) decides LOOP_LINEAR.
func _add_clips_from(glb_path: String, skeleton: Skeleton3D, lib: AnimationLibrary, loop_test: Callable) -> void:
	var ual: Node = load(glb_path).instantiate()
	var player: AnimationPlayer = ual.find_children("", "AnimationPlayer", true, false)[0]
	var ual_skel: Skeleton3D = ual.find_children("", "Skeleton3D", true, false)[0]
	var pelvis := ual_skel.find_bone("pelvis")
	var ratio := 1.0
	if pelvis >= 0 and skeleton.find_bone("pelvis") >= 0:
		var a := ual_skel.get_bone_global_rest(pelvis).origin.y
		var b := skeleton.get_bone_global_rest(skeleton.find_bone("pelvis")).origin.y
		if absf(a) > 0.01:
			ratio = b / a
	var source := player.get_animation_library("")
	for anim_name in source.get_animation_list():
		if lib.has_animation(anim_name):
			continue
		var anim: Animation = source.get_animation(anim_name).duplicate(true)
		for t in anim.get_track_count():
			if anim.track_get_type(t) == Animation.TYPE_POSITION_3D:
				for k in anim.track_get_key_count(t):
					anim.track_set_key_value(t, k, (anim.track_get_key_value(t, k) as Vector3) * ratio)
		if loop_test.call(str(anim_name)):
			anim.loop_mode = Animation.LOOP_LINEAR
		lib.add_animation(anim_name, anim)
	ual.free()


# One animation library per body type, with the pelvis translation keys
# rescaled from the UAL mannequins to that body's proportions. UAL2 adds any
# clip UAL1 doesn't have (e.g. Consume); its own *_Loop clips loop too.
func _library(female: bool, skeleton: Skeleton3D, frame_key := "") -> AnimationLibrary:
	# a reshaped frame (child legs, an old back) has its own pelvis height: its own clips
	var key := ("F" if female else "M") + frame_key
	if libraries.has(key):
		return libraries[key]
	var lib := AnimationLibrary.new()
	if frame_key == "AI" and ResourceLoader.exists(PLAYER_ANIMS):
		# the player's own clips, made by Meshy and retargeted to this skeleton
		# (tools/boy/meshy_retarget.py); the UAL clips fill in everything else
		_add_clips_from(PLAYER_ANIMS, skeleton, lib, func(n: String) -> bool: return n in LOOPS)
		if ResourceLoader.exists(PLAYER_MOCAP):
			_add_clips_from(PLAYER_MOCAP, skeleton, lib, func(_n: String) -> bool: return false)
	_add_clips_from(ROOT + "characters/UAL1_Standard.glb", skeleton, lib, func(n: String) -> bool: return n in LOOPS)
	_add_clips_from(ROOT + "characters/UAL2_Standard.glb", skeleton, lib, func(n: String) -> bool: return n.ends_with("_Loop") or n in LOOPS)
	# bow draw/hold/release and rod hold, keyed by IK on this skeleton
	preload("res://game/life/activities/BowAnimations.gd").build(skeleton, lib)
	# Kamehameha: the two-hand charge at the hip and the lunging push
	preload("res://game/KameAnimations.gd").build(skeleton, lib)
	if lib.has_animation("Meshy_Kame_Charge"):
		# the player's Meshy gather (crouched, both hands cupped low) replaces the built charge
		var gather: Animation = lib.get_animation("Meshy_Kame_Charge").duplicate(true)
		gather.loop_mode = Animation.LOOP_PINGPONG # a held breath while K is down
		lib.remove_animation("Kame_Charge")
		lib.add_animation("Kame_Charge", gather)
	# the other skills' cast poses (shield, heal, fireflies, whirlwind, slam)
	preload("res://game/SkillPoses.gd").build(skeleton, lib)
	preload("res://game/LocomotionAnimations.gd").build(skeleton, lib)
	libraries[key] = lib
	return lib


func _hair(name: String) -> MeshInstance3D:
	if not hair_scenes.has(name):
		hair_scenes[name] = load(ROOT + "hair/%s.gltf" % name)
	var scene: Node = (hair_scenes[name] as PackedScene).instantiate()
	var meshes := scene.find_children("", "MeshInstance3D", true, false)
	if meshes.is_empty():
		scene.free()
		return null
	var mi: MeshInstance3D = meshes[0]
	mi.get_parent().remove_child(mi)
	scene.free()
	return mi


# ---------------------------------------------------------------- outfit

func _colour(mi: MeshInstance3D) -> Color:
	var m := mi.get_active_material(0)
	return (m as BaseMaterial3D).albedo_color if m is BaseMaterial3D else Color.GRAY


func _meshes(node: Node) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	for c in node.get_children():
		if c is MeshInstance3D and c.mesh != null:
			out.append(c)
	return out


func _box(mi: MeshInstance3D, space: Transform3D = Transform3D.IDENTITY) -> AABB:
	return space * mi.transform * mi.mesh.get_aabb()


func read_outfit(leg: Node3D, arm: Node3D, torso: Node3D) -> Dictionary:
	var o := {"skin": Color("c89a78"), "shirt": Color("e8e2d4"), "sleeve": 0.4, "pants": Color("3d4a5c"), "pants_len": 0.6, "shoe": Color("2c2a28"), "hair": Color("1d1a18"), "long_hair": false, "scarf": false, "hats": [], "bags": []}
	var arm_meshes := _meshes(arm)
	arm_meshes.sort_custom(func(a, b): return _box(a).position.y < _box(b).position.y)
	if arm_meshes.is_empty():
		return o
	o.skin = _colour(arm_meshes[0])
	var arm_top := _box(arm_meshes[-1])
	var arm_len := maxf(arm_top.end.y - _box(arm_meshes[0]).position.y, 0.01)
	o.sleeve = 0.0
	for mi in arm_meshes:
		if not _colour(mi).is_equal_approx(o.skin):
			o.sleeve = clampf((arm_top.end.y - _box(mi).position.y) / arm_len, 0.0, 1.0)
	var leg_len := maxf(leg.position.y, 0.01)
	var clothes: Array = []
	for mi in _meshes(leg):
		if not _colour(mi).is_equal_approx(o.skin):
			clothes.append([_box(mi, leg.transform), _colour(mi)])
	clothes.sort_custom(func(a, b): return a[0].end.y > b[0].end.y)
	if clothes.size() > 0:
		o.pants = clothes[0][1]
		o.pants_len = clampf((leg_len - clothes[0][0].position.y) / leg_len, 0.2, 1.0)
	if clothes.size() > 1:
		o.shoe = clothes[-1][1]
	var torso_meshes := _meshes(torso)
	var best := 0.0
	var neck_top := 0.56
	var torso_main: MeshInstance3D = null
	for mi in torso_meshes:
		var b := _box(mi)
		var vol := b.size.x * b.size.y * b.size.z
		if b.get_center().y < 0.45 and vol > best:
			best = vol
			torso_main = mi
	if torso_main != null:
		o.shirt = _colour(torso_main)
		neck_top = _box(torso_main).end.y
	var head := AABB()
	var head_vol := 0.0
	for mi in torso_meshes:
		var b := _box(mi)
		if b.get_center().y > neck_top + 0.05 and _colour(mi).is_equal_approx(o.skin):
			var vol := b.size.x * b.size.y * b.size.z
			if vol > head_vol:
				head_vol = vol
				head = b
	var hair_vol := 0.0
	for mi in torso_meshes:
		var b := _box(mi)
		var c := _colour(mi)
		if mi == torso_main or head_vol <= 0.0:
			continue
		var above := b.get_center().y > neck_top + 0.05
		if above and b.size.x > head.size.x * 1.25:
			o.hats.append(mi)
		elif above and c.v < 0.45 and not c.is_equal_approx(o.skin) and b.size.x > head.size.x * 0.3:
			var vol := b.size.x * b.size.y * b.size.z
			if vol > hair_vol:
				hair_vol = vol
				o.hair = c
			if b.position.y < head.get_center().y - head.size.y * 0.42:
				o.long_hair = true
		elif not above and b.get_center().z < -0.12 and b.size.y > 0.2:
			o.bags.append(mi) # school bag body (straps are dropped)
		elif not above and c.h * 360.0 < 12.0 and c.s > 0.5 and b.get_center().z > 0.1:
			o.scarf = true
	o.head_box = head
	return o


# ---------------------------------------------------------------- build

func build(body: Node3D, child: bool, seed: int, outfit_override: Dictionary = {}) -> Dictionary:
	if str(body.name) == "Player" and child and ResourceLoader.exists(PLAYER3):
		return _build_player3(body)
	if str(body.name) == "Player" and child and ResourceLoader.exists(AI_BOY):
		return _build_ai_boy(body)
	var leg_l: Node3D
	var arm_l: Node3D
	for n in body.get_children():
		if str(n.name).ends_with("Leg_L"):
			leg_l = n
	for n in body.find_children("*Arm_L", "Node3D", true, false):
		arm_l = n
	if leg_l == null or arm_l == null:
		return {}
	var torso := arm_l.get_parent() as Node3D
	var outfit := read_outfit(leg_l, arm_l, torso)
	# an override may force the body type (the áo dài teacher, 3c Task 3)
	var female: bool = bool(outfit_override.get("female", outfit.long_hair))
	outfit.female = female
	outfit.child = child
	if child:
		# Primary-school pupil, 1991: white short-sleeved shirt, navy
		# shorts/skirt to the knee, red scarf. Pupils use the flat-chested
		# base body; girls are told apart by their hair.
		outfit.shirt = Color(0.93, 0.93, 0.9)
		outfit.sleeve = 0.4
		outfit.pants = Color(0.13, 0.17, 0.32)
		outfit.pants_len = 0.6
		outfit.scarf = true
	for key in outfit_override:
		outfit[key] = outfit_override[key]
	# soft adults (the elder, the officer): muscle relief smoothed away; "old" also stoops
	var old := str(outfit.get("age", "")) == "old"
	if not child:
		outfit.soft_k = SOFT_K if (bool(outfit.get("soft", false)) or old) else 0.0
	var frame: Dictionary = (CHUBBY_FRAME if str(outfit.get("build", "")) == "chubby" else CHILD_FRAME) if child else (OLD_FRAME if old else (SOFT_FRAME if float(outfit.get("soft_k", 0.0)) > 0.0 else {}))
	# a Meshy villager for this role when one has been made (the Quaternius body otherwise)
	var npc_rig := _build_npc(body, _npc_kind(outfit, child, female, old, seed), child)
	if not npc_rig.is_empty():
		return npc_rig

	var model: Node3D = _model(female and not child).instantiate()
	model.name = "Realistic body"
	var skeleton: Skeleton3D = model.find_children("", "Skeleton3D", true, false)[0]
	var body_mesh: MeshInstance3D = null
	for mi in skeleton.get_children():
		if mi is MeshInstance3D and str(mi.name).to_lower().begins_with("superhero"):
			body_mesh = mi
	if body_mesh == null:
		model.free()
		return {}
	if not frame.is_empty():
		_fit_frame(skeleton, frame)
	var height := body_mesh.mesh.get_aabb().size.y
	var target := (1.3 if child else (1.56 if female else 1.66))
	var s := target / maxf(height, 0.1)
	# undo the rig's own scale so heights are in world metres
	var parent_scale := body.scale.y if body.scale.y > 0.0 else 1.0
	model.scale = Vector3.ONE * (s / parent_scale)
	body.add_child(model)

	# hide the chibi parts; keep hats and bags to refit below
	for mi in body.find_children("", "MeshInstance3D", true, false):
		if model.is_ancestor_of(mi) or mi in outfit.hats or mi in outfit.bags:
			continue
		mi.visible = false

	_dress(body_mesh, skeleton, outfit, child)
	if float(outfit.get("tunic", 0.0)) > 0.0:
		_add_tunic_panels(body_mesh, skeleton, outfit)

	# hair (skinned to the Head bone) and eyebrow tint
	var style: String
	if outfit.has("hair_style"):
		style = str(outfit.hair_style)
	elif female:
		style = ["Hair_Long", "Hair_Buns"][seed % 2]
	else:
		style = ["Hair_SimpleParted", "Hair_Buzzed"][seed % 2]
	var hair := _hair(style)
	if hair != null:
		hair.set_meta("hair_style", style)
		skeleton.add_child(hair)
		hair.skeleton = NodePath("..")
		if not frame.is_empty():
			_fit_mesh(hair, skeleton, frame)
		_tint_hair(hair, outfit.hair)
	for mi in skeleton.get_children():
		if mi is MeshInstance3D and str(mi.name) == "Eyebrows":
			_tint_hair(mi, outfit.hair)
	var face := _face_frame(skeleton) # taken before anything is reshaped; set_child_gender reuses it
	if child:
		# head, face, eyes, brows and hair are reshaped together in bind
		# space; a bone scale would be reset by the animation player
		for mi in skeleton.get_children():
			if mi is MeshInstance3D and mi != body_mesh:
				_reshape_mesh(mi, skeleton, face, str(mi.name))

	# animation
	var player := AnimationPlayer.new()
	player.name = "Realistic animation"
	model.add_child(player)
	player.root_node = NodePath("..")
	player.add_animation_library("", _library(female, skeleton, str(frame.get("key", ""))))
	player.play("Idle")
	player.seek(randf() * 2.0, true)

	# accessories
	var head_holder := _holder(skeleton, "Head", Vector3(0.0, 0.19 * target / 1.66 / s - (CHILD_HEAD_DROP - 0.003 if child else 0.0), 0.01 / s))
	for hat in outfit.hats:
		var hb := _box(hat)
		var width := maxf(hb.size.x, hb.size.z)
		var k := (0.5 if not child else 0.42) / maxf(width, 0.01) / s
		var holder := head_holder
		hat.get_parent().remove_child(hat)
		holder.add_child(hat)
		hat.transform = Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * k), Vector3.ZERO) * Transform3D(Basis.IDENTITY, -Vector3(hb.get_center().x, hb.position.y, hb.get_center().z)) * hat.transform
	var chest := _holder(skeleton, "spine_03", Vector3.ZERO)
	var bag_box := AABB()
	var first := true
	for bag in outfit.bags:
		bag_box = _box(bag) if first else bag_box.merge(_box(bag))
		first = false
	for bag in outfit.bags:
		var k := 0.36 * (target / 1.66) / maxf(bag_box.size.y, 0.01) / s
		bag.get_parent().remove_child(bag)
		chest.add_child(bag)
		bag.transform = Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * k), Vector3(0.0, -0.08 / s, -0.13 / s)) * Transform3D(Basis.IDENTITY, -Vector3(bag_box.get_center().x, bag_box.get_center().y, bag_box.end.z)) * bag.transform
	var hand := _holder(skeleton, "hand_r", Vector3.ZERO)
	return {"anim": player, "hand_r": hand, "model": model, "scale": s, "current": "Idle", "skeleton": skeleton, "hair_color": outfit.hair, "child": child, "face": face}



# The player's own model (AI_BOY): no outfit painting, hair or reshaping, it is
# already the picture. The chibi parts, hat and bag included, are hidden (the
# picture has none). Same rig dict as build(), with "ai": true.
# Which Meshy villager a person gets: an outfit may name one ("npc": "police";
# "" keeps the Quaternius body), else by age, sex and clothes.
func _npc_kind(o: Dictionary, child: bool, female: bool, old: bool, seed: int) -> String:
	if o.has("npc"):
		return str(o.npc)
	if child:
		if str(o.get("build", "")) == "chubby":
			return "boy_chubby"
		if bool(o.get("scarf", false)):
			return "girl_school" if female else "boy_chubby"
		return "girl_home" if female else "boy_home"
	if old:
		return "grandma" if female else "old_man"
	if female and float(o.get("tunic", 0.0)) > 0.0:
		return "teacher"
	var pool: Array = ["farmer_w", "seller", "town_w"] if female else ["farmer_m", "town_m", "old_man", "farmer_m"]
	return str(pool[absi(seed) % pool.size()])


func _build_npc(body: Node3D, kind: String, child: bool) -> Dictionary:
	if kind == "" or not ResourceLoader.exists(NPC_DIR + kind + ".glb"):
		return {}
	var model: Node3D = preload("res://game/SceneCache.gd").get_scene(NPC_DIR + kind + ".glb").instantiate() # kept loaded: crooks and officers are built in play
	model.name = "Realistic body"
	var skeleton: Skeleton3D = model.find_children("", "Skeleton3D", true, false)[0]
	skeleton.get_parent().name = "Armature" # the clips address "Armature/Skeleton3D:<bone>"
	skeleton.name = "Skeleton3D"
	var s := float(NPC_HEIGHT.get(kind, 1.6)) / 1.3
	var parent_scale := body.scale.y if body.scale.y > 0.0 else 1.0
	model.scale = Vector3.ONE * (s / parent_scale)
	body.add_child(model)
	for mi in body.find_children("", "MeshInstance3D", true, false):
		if not model.is_ancestor_of(mi):
			mi.visible = false
	for mi in model.find_children("", "MeshInstance3D", true, false):
		mi.set_meta("realism_keep", true)
		var m := (mi as MeshInstance3D).mesh
		for si in m.get_surface_count():
			var mat := m.surface_get_material(si)
			if mat is BaseMaterial3D:
				mat = mat.duplicate()
				mat.metallic = 0.0
				mat.metallic_texture = null
				mat.roughness = maxf(mat.roughness, 0.75)
				(mi as MeshInstance3D).set_surface_override_material(si, mat)
	var player := AnimationPlayer.new()
	player.name = "Realistic animation"
	model.add_child(player)
	player.root_node = NodePath("..")
	player.add_animation_library("", _library(false, skeleton, "N_npc"))
	player.play("Idle")
	var hand := _holder(skeleton, "hand_r", Vector3.ZERO)
	return {"anim": player, "hand_r": hand, "model": model, "scale": s, "current": "Idle", "skeleton": skeleton, "hair_color": Color("1d1a18"), "child": child, "face": {}, "ai": true, "npc": kind}


func _build_ai_boy(body: Node3D) -> Dictionary:
	var model: Node3D = (load(AI_BOY) as PackedScene).instantiate()
	model.name = "Realistic body"
	var skeleton: Skeleton3D = model.find_children("", "Skeleton3D", true, false)[0]
	# the UAL clips address "Armature/Skeleton3D:<bone>"
	skeleton.get_parent().name = "Armature"
	skeleton.name = "Skeleton3D"
	var parent_scale := body.scale.y if body.scale.y > 0.0 else 1.0
	model.scale = Vector3.ONE / parent_scale
	body.add_child(model)
	for mi in body.find_children("", "MeshInstance3D", true, false):
		if not model.is_ancestor_of(mi):
			mi.visible = false
	# the generator's PBR maps read as wet plastic under the sun: keep them matte
	for mi in model.find_children("", "MeshInstance3D", true, false):
		mi.set_meta("realism_keep", true)
		var m := (mi as MeshInstance3D).mesh
		for si in m.get_surface_count():
			var mat := m.surface_get_material(si)
			if mat is BaseMaterial3D:
				mat = mat.duplicate()
				mat.metallic = 0.0
				mat.metallic_texture = null
				mat.roughness = maxf(mat.roughness, 0.8)
				(mi as MeshInstance3D).set_surface_override_material(si, mat)
	var player := AnimationPlayer.new()
	player.name = "Realistic animation"
	model.add_child(player)
	player.root_node = NodePath("..")
	player.add_animation_library("", _library(false, skeleton, "AI"))
	player.play("Idle")
	var hand := _holder(skeleton, "hand_r", Vector3.ZERO)
	return {"anim": player, "hand_r": hand, "model": model, "scale": 1.0, "current": "Idle", "skeleton": skeleton, "hair_color": Color("1d1a18"), "child": true, "face": {}, "ai": true}


# The player: everything from player3.glb. No UAL clips, no clips built on the
# Quaternius skeleton (Kame/Skill/Bow/Locomotion builders): the file's own library is
# the whole set, and PlayerBones maps the role names the shared code asks for.
func _build_player3(body: Node3D) -> Dictionary:
	var model: Node3D = (load(PLAYER3) as PackedScene).instantiate()
	model.name = "Realistic body"
	var skeleton: Skeleton3D = model.find_children("", "Skeleton3D", true, false)[0]
	PlayerBones.setup_meshy(skeleton)
	var parent_scale := body.scale.y if body.scale.y > 0.0 else 1.0
	model.scale = Vector3.ONE / parent_scale
	body.add_child(model)
	for mi in body.find_children("", "MeshInstance3D", true, false):
		if not model.is_ancestor_of(mi):
			mi.visible = false
	for mi in model.find_children("", "MeshInstance3D", true, false):
		mi.set_meta("realism_keep", true)
		var m := (mi as MeshInstance3D).mesh
		for si in m.get_surface_count():
			var mat := m.surface_get_material(si)
			if mat is BaseMaterial3D:
				mat = mat.duplicate()
				mat.metallic = 0.0
				mat.metallic_texture = null
				mat.roughness = maxf(mat.roughness, 0.8)
				(mi as MeshInstance3D).set_surface_override_material(si, mat)
	var player: AnimationPlayer = model.find_children("", "AnimationPlayer", true, false)[0]
	player.name = "Realistic animation"
	var loops: Array = []
	var meta := FileAccess.get_file_as_string(PLAYER3.get_basename() + ".json")
	if meta != "":
		loops = (JSON.parse_string(meta) as Dictionary).get("loops", [])
	var lib: AnimationLibrary = player.get_animation_library("")
	for n in lib.get_animation_list():
		var a: Animation = lib.get_animation(n)
		a.loop_mode = Animation.LOOP_LINEAR if str(n) in loops else Animation.LOOP_NONE
	if lib.has_animation("Kame_Charge"):
		lib.get_animation("Kame_Charge").loop_mode = Animation.LOOP_PINGPONG # a held breath while K is down
	player.play("Idle")
	# held things sit inside the palm, not on the wrist joint (PlayerBones.PALM)
	var hb := skeleton.get_bone_global_rest(PlayerBones.find(skeleton, "hand_r")).basis
	var hand := _holder(skeleton, "hand_r", hb * PlayerBones.palm(skeleton, "r"))
	return {"anim": player, "hand_r": hand, "model": model, "scale": 1.0, "current": "Idle", "skeleton": skeleton, "hair_color": Color("1d1a18"), "child": true, "face": {}, "ai": true, "meshy": true}


# ---------------------------------------------------------------- frame
# A reshaped frame moves the skeleton's joints and every skinned mesh through the
# same point map in bind space, so the rig animates as before (the clips only
# rotate, plus the pelvis height, which the frame's own library rescales) while
# the child has shorter legs, narrower shoulders and shorter arms, or an old person
# a forward-leaning back. A bone scale would be reset by the animation player.

func _frame_point(p: Vector3, f: Dictionary, shoulders := true) -> Vector3:
	var q := p
	var leg: float = f.leg
	if leg != 1.0 and p.y > ANKLE_Y:
		if p.y < HIP_Y:
			q.y = ANKLE_Y + (p.y - ANKLE_Y) * leg
		else:
			q.y = ANKLE_Y + (HIP_Y - ANKLE_Y) * leg + (p.y - HIP_Y)
	var ax := absf(p.x)
	if shoulders and ax > 0.03 and (float(f.shoulder) != 1.0 or float(f.arm) != 1.0):
		# the shoulder girdle and arms only (not the hips, legs or head)
		var wy := smoothstep(0.9, 1.1, p.y) * (1.0 - smoothstep(1.5, 1.58, p.y))
		var mapped := 0.03 + minf(ax - 0.03, 0.18) * float(f.shoulder) + maxf(ax - 0.21, 0.0) * float(f.arm)
		q.x = signf(p.x) * lerpf(ax, mapped, wy)
	if float(f.lean) != 0.0:
		q.z += float(f.lean) * smoothstep(0.95, 1.65, p.y)
	return q


# Moves every joint of `skeleton` (and re-poses it to the new rest) and reshapes the
# skinned meshes it carries. Bone orientations are kept; parents come first.
func _fit_frame(skeleton: Skeleton3D, f: Dictionary) -> void:
	var count := skeleton.get_bone_count()
	var newg: Array[Transform3D] = []
	newg.resize(count)
	var rest0: Array[Transform3D] = []
	rest0.resize(count)
	for b in count:
		var g := skeleton.get_bone_global_rest(b)
		rest0[b] = g
		newg[b] = Transform3D(g.basis, _frame_point(g.origin, f, true))
	skeleton.set_meta("rest0", rest0) # the unreshaped rest, for meshes fitted later (hair)
	for b in count:
		var par := skeleton.get_bone_parent(b)
		skeleton.set_bone_rest(b, newg[b] if par < 0 else newg[par].affine_inverse() * newg[b])
	skeleton.reset_bone_poses()
	for mi in skeleton.get_children():
		if mi is MeshInstance3D and mi.mesh != null:
			_fit_mesh(mi, skeleton, f)


# One skinned mesh through the frame's point map, with its skin binds refitted to
# the moved joints. Shared per source mesh and frame.
func _fit_mesh(mi: MeshInstance3D, skeleton: Skeleton3D, f: Dictionary) -> void:
	var src := mi.mesh as ArrayMesh
	if src == null:
		return
	var rest0: Array = skeleton.get_meta("rest0", [])
	if rest0.is_empty():
		return
	var pelvis := skeleton.find_bone("pelvis")
	var key := "%d/%s/%.3f" % [src.get_instance_id(), f.key, (rest0[pelvis] as Transform3D).origin.y]
	var is_body := src.get_aabb().size.y > 1.0 # the shoulder narrowing is the body's; hair and face only move
	if not _fitted.has(key):
		# where each skin bind puts the mesh at the unreshaped rest (Hair_Long's
		# head bind is not the body's, it sits the hair on the head)
		var at_rest: Array[Transform3D] = []
		if mi.skin != null:
			for i in mi.skin.get_bind_count():
				var bi := mi.skin.get_bind_bone(i)
				var nm := mi.skin.get_bind_name(i)
				if nm != "":
					bi = skeleton.find_bone(nm)
				at_rest.append((rest0[bi] as Transform3D) * mi.skin.get_bind_pose(i) if bi >= 0 else Transform3D.IDENTITY)
		var out := ArrayMesh.new()
		for sfc in src.get_surface_count():
			var arrays := src.surface_get_arrays(sfc)
			for ci in [Mesh.ARRAY_CUSTOM0, Mesh.ARRAY_CUSTOM1, Mesh.ARRAY_CUSTOM2, Mesh.ARRAY_CUSTOM3]:
				arrays[ci] = null
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var bones = arrays[Mesh.ARRAY_BONES]
			var weights = arrays[Mesh.ARRAY_WEIGHTS]
			var per := 0 if bones == null else (bones as PackedInt32Array).size() / maxi(verts.size(), 1)
			for v in verts.size():
				var placed := verts[v]
				if per > 0 and not at_rest.is_empty():
					placed = Vector3.ZERO
					var wsum := 0.0
					for k in per:
						var w: float = weights[v * per + k]
						var bi: int = bones[v * per + k]
						if w > 0.0 and bi < at_rest.size():
							placed += (at_rest[bi] * verts[v]) * w
							wsum += w
					placed = placed / wsum if wsum > 0.0 else verts[v]
				verts[v] = _frame_point(placed, f, is_body)
			arrays[Mesh.ARRAY_VERTEX] = verts
			var flags := src.surface_get_format(sfc) & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS
			out.add_surface_from_arrays(src.surface_get_primitive_type(sfc), arrays, [], {}, flags)
			out.surface_set_material(sfc, src.surface_get_material(sfc))
		_fitted[key] = out
	mi.mesh = _fitted[key]
	if mi.skin != null:
		var skin: Skin = mi.skin.duplicate()
		for i in skin.get_bind_count():
			var bi := skin.get_bind_bone(i)
			var nm := skin.get_bind_name(i)
			if nm != "":
				bi = skeleton.find_bone(nm)
			if bi >= 0:
				skin.set_bind_pose(i, skeleton.get_bone_global_rest(bi).affine_inverse())
		mi.skin = skin


# The hair style now on a built body ("" when it has none).
func child_hair_style(info: Dictionary) -> String:
	var skeleton = info.get("skeleton")
	if not (skeleton is Skeleton3D):
		return ""
	for c in (skeleton as Skeleton3D).get_children():
		if c is MeshInstance3D and c.has_meta("hair_style"):
			return str(c.get_meta("hair_style"))
	return ""


# The player's boy or girl (S4, character creation). A child uses the same
# flat-chested base body either way (pupils are told apart by their hair), so
# the girl is the boy with a girl's hair: long, or in two buns. Swaps the hair
# of an already built body in place (same tint and child head reshape as
# build()); the outfit, the animation and everything attached stay.
const GIRL_HAIR := "Hair_Long" # the same cut the school girls wear
const BOY_HAIR := "Hair_SimpleParted"


func set_child_gender(info: Dictionary, girl: bool, style_override := "") -> void:
	if bool(info.get("ai", false)):
		return # the player's own model has its hair
	var skeleton = info.get("skeleton")
	if not (skeleton is Skeleton3D):
		return
	var style := style_override if style_override != "" else (GIRL_HAIR if girl else BOY_HAIR)
	if child_hair_style(info) == style:
		return
	for c in (skeleton as Skeleton3D).get_children():
		if c is MeshInstance3D and (c.has_meta("hair_style") or c.has_meta("hair_under")):
			skeleton.remove_child(c)
			c.queue_free()
	var colour: Color = info.get("hair_color", Color("1d1a18"))
	var face: Dictionary = info.get("face", _face_frame(skeleton))
	var is_child := bool(info.get("child", true))
	if style in ["Hair_Long", "Hair_Buns"]:
		# the strands of these cuts leave the crown of a child's larger head bare: a
		# close-cropped cap in the same colour goes underneath so skin never shows through
		var under := _hair("Hair_Buzzed")
		if under != null:
			under.set_meta("hair_under", true)
			skeleton.add_child(under)
			under.skeleton = NodePath("..")
			if is_child:
				_fit_mesh(under, skeleton, CHILD_FRAME)
			_tint_hair(under, colour)
			if is_child:
				_reshape_mesh(under, skeleton, face, str(under.name))
	var hair := _hair(style)
	if hair == null:
		return
	hair.set_meta("hair_style", style)
	skeleton.add_child(hair)
	hair.skeleton = NodePath("..")
	if is_child:
		_fit_mesh(hair, skeleton, CHILD_FRAME)
	_tint_hair(hair, colour)
	if is_child:
		_reshape_mesh(hair, skeleton, face, str(hair.name))


# A node that follows `bone` but is oriented like the skeleton's rest space
# (bone axes in this rig are not aligned with the body), offset in skeleton
# units from the bone origin.
func _holder(skeleton: Skeleton3D, bone: String, offset: Vector3) -> Node3D:
	var attach := BoneAttachment3D.new()
	var idx := PlayerBones.find(skeleton, bone)
	attach.bone_name = skeleton.get_bone_name(idx) if idx >= 0 else bone
	skeleton.add_child(attach)
	var holder := Node3D.new()
	attach.add_child(holder)
	if idx >= 0:
		var rest := skeleton.get_bone_global_rest(idx)
		holder.transform = rest.affine_inverse() * Transform3D(Basis.IDENTITY, rest.origin + offset)
	return holder


# Per 2.5 cm height band of the torso: [half width, front depth], taken
# over torso-weighted vertices, used to build a smooth child chest.
func _torso_bands(verts: PackedVector3Array, bones: PackedInt32Array, weights: PackedFloat32Array, per: int, torso_bones: Dictionary, centre: Vector3) -> Dictionary:
	var out := {}
	for v in verts.size():
		var tw := 0.0
		for k in per:
			if torso_bones.has(int(bones[v * per + k])):
				tw += weights[v * per + k]
		if tw < 0.6:
			continue
		var p := verts[v]
		var key := int(p.y * 40.0)
		var b: Array = out.get(key, [0.0, 0.0, 0.0])
		b[0] = maxf(b[0], absf(p.x - centre.x))
		b[1] = maxf(b[1], p.z - centre.z)
		b[2] = maxf(b[2], centre.z - p.z)
		out[key] = b
	# smooth depths across neighbouring bands so no muscle ridges remain
	var smoothed := {}
	for key in out:
		var sum := 0.0
		var sum_back := 0.0
		var n := 0
		for d in range(-3, 4):
			if out.has(key + d):
				sum += float(out[key + d][1])
				sum_back += float(out[key + d][2])
				n += 1
		smoothed[key] = [out[key][0], sum / float(n) * 0.92, sum_back / float(n) * 0.92]
	return smoothed


# Reference points of the head in bind space: the Head bone origin and
# the eye line (centre of the Eyes mesh), used to reshape a child's face.
func _face_frame(skeleton: Skeleton3D) -> Dictionary:
	var head := skeleton.find_bone("Head")
	var origin: Vector3 = skeleton.get_bone_global_rest(head).origin if head >= 0 else Vector3.ZERO
	var eye_y := origin.y + 0.09
	for mi in skeleton.get_children():
		if mi is MeshInstance3D and str(mi.name) == "Eyes" and mi.mesh != null:
			eye_y = mi.mesh.get_aabb().get_center().y
	return {"origin": origin, "eye_y": eye_y}


# Child head: scaled up about the Head bone and dropped a little (a short neck),
# with a rounder, taller cranium, fuller cheeks over a shorter, narrower lower
# face (small chin) and a small nose, so it reads as a pupil, not an adult.
func _child_head(p: Vector3, w: float, face: Dictionary) -> Vector3:
	var o: Vector3 = face.origin
	var q := p - o
	var eye_rel: float = float(face.eye_y) - o.y
	# the nose (a bump on the midline just under the eyes) is worn down first
	var nose := exp(-pow(q.x / 0.024, 2.0)) * exp(-pow((q.y - (eye_rel - 0.045)) / 0.032, 2.0)) * smoothstep(0.04, 0.09, q.z)
	q.z -= 0.024 * nose
	if q.y < eye_rel:
		var t := clampf((eye_rel - q.y) / 0.13, 0.0, 1.0)
		var front := smoothstep(-0.03, 0.05, q.z)
		var cheek := sin(clampf(t / 0.75, 0.0, 1.0) * PI) * front
		q.x *= lerpf(1.0, 0.84, t) * (1.0 + 0.09 * cheek)
		q.z = lerpf(q.z, q.z * 0.88, t)
		q.y = eye_rel - (eye_rel - q.y) * 0.78
	else:
		var above := q.y - eye_rel
		q.x *= 1.0 + 0.05 * smoothstep(0.0, 0.06, above)
		q.y = eye_rel + above * 1.06
	q *= CHILD_HEAD
	q.y -= CHILD_HEAD_DROP
	return p.lerp(o + q, clampf(w, 0.0, 1.0))


# Apply the child head reshape to a head-skinned mesh (eyes, brows, hair).
func _reshape_mesh(mi: MeshInstance3D, skeleton: Skeleton3D, face: Dictionary, part: String) -> void:
	var mesh := mi.mesh as ArrayMesh
	if mesh == null:
		return
	var names: Array[String] = []
	if mi.skin != null:
		for i in mi.skin.get_bind_count():
			var bn: String = mi.skin.get_bind_name(i)
			if bn == "" and mi.skin.get_bind_bone(i) >= 0:
				bn = skeleton.get_bone_name(mi.skin.get_bind_bone(i))
			names.append(bn)
	var out := ArrayMesh.new()
	for sfc in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(sfc)
		for ci in [Mesh.ARRAY_CUSTOM0, Mesh.ARRAY_CUSTOM1, Mesh.ARRAY_CUSTOM2, Mesh.ARRAY_CUSTOM3]:
			arrays[ci] = null
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var bones = arrays[Mesh.ARRAY_BONES]
		var weights = arrays[Mesh.ARRAY_WEIGHTS]
		var per := 0 if bones == null else (bones as PackedInt32Array).size() / maxi(verts.size(), 1)
		var centre := mesh.get_aabb().get_center()
		for v in verts.size():
			var hw := 1.0
			if per > 0:
				hw = 0.0
				for k in per:
					var bi: int = bones[v * per + k]
					var bname: String = names[bi] if bi < names.size() else skeleton.get_bone_name(bi)
					if bname == "Head":
						hw += weights[v * per + k]
			var p := verts[v]
			var size := mesh.get_aabb().size
			if part == "Eyebrows":
				p = centre + (p - centre) * Vector3(0.92, 0.5, 1.0) # thin, light child brows
				# raised and flattened: adult brows slope down to the nose, which reads as a frown
				p.y += 0.002 + maxf(0.0, 0.06 - absf(p.x - centre.x)) * 0.09
			elif part == "Eyes":
				# children's eyes are larger relative to the face
				var side := signf(p.x - centre.x)
				var eye := Vector3(centre.x + side * (size.x - size.y) * 0.5, centre.y, centre.z)
				p = eye + (p - eye) * 1.24
			verts[v] = _child_head(p, hw, face)
		arrays[Mesh.ARRAY_VERTEX] = verts
		var flags := mesh.surface_get_format(sfc) & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS
		out.add_surface_from_arrays(mesh.surface_get_primitive_type(sfc), arrays, [], {}, flags)
		out.surface_set_material(out.get_surface_count() - 1, mi.get_active_material(sfc))
	mi.mesh = out


func _tint_hair(mi: MeshInstance3D, colour: Color) -> void:
	for sfc in mi.mesh.get_surface_count():
		var m := mi.get_active_material(sfc)
		if m is BaseMaterial3D:
			var d := m.duplicate() as BaseMaterial3D
			d.albedo_color = Color.from_hsv(colour.h, colour.s * 0.6, clampf(colour.v * 0.9 + 0.12, 0.1, 0.5))
			d.roughness = 0.45
			d.metallic_specular = 0.55
			mi.set_surface_override_material(sfc, d)


# Bake clothing regions into vertex colours from each vertex's bone weights.
func _dress(mi: MeshInstance3D, skeleton: Skeleton3D, o: Dictionary, child: bool) -> void:
	var mesh := mi.mesh as ArrayMesh
	var region := {}
	var sleeve: float = o.sleeve
	var long_pants: bool = o.pants_len > 0.8
	for b in skeleton.get_bone_count():
		var n := skeleton.get_bone_name(b)
		var r := Color(0, 0, 0, 0)
		if n.begins_with("spine") or n.begins_with("clavicle"):
			r = Color(1, 0, 0, 0)
		elif n == "pelvis" or n.begins_with("thigh"):
			r = Color(0, 1, 0, 0)
		elif n.begins_with("calf"):
			r = Color(0, 1 if long_pants else 0, 0, 0)
		elif n.begins_with("foot") or n.begins_with("ball"):
			r = Color(0, 0, 1, 0)
		elif n.begins_with("upperarm"):
			r = Color(1 if sleeve > 0.15 else 0, 0, 0, 0)
		elif n.begins_with("lowerarm"):
			r = Color(1 if sleeve > 0.75 else 0, 0, 0, 0)
		region[b] = r
	# slimming: superhero build -> ordinary villager build
	var torso_k := Vector2(0.84, 0.86) if not o.get("female", false) else Vector2(0.94, 0.86)
	var limb_extra := 1.0
	var is_child: bool = o.get("child", false)
	# how far the sculpted muscle relief is smoothed away: fully for a child, by
	# the outfit's soft_k for a soft adult (the elder, the officer)
	var smooth := 1.0 if is_child else float(o.get("soft_k", 0.0))
	if is_child:
		# a child's narrow chest; the shoulders are already narrowed by the frame
		torso_k = Vector2(0.9, 0.78)
		limb_extra = 0.8
	elif smooth > 0.0:
		torso_k *= Vector2(0.96, 0.95) # the shoulders are already narrowed by the frame
		limb_extra = 0.86
	# outfit "build": "chubby" (Cu Tí): a round trunk, fuller arms and legs, a little belly; the
	# height, the shoulder frame and the head are the same as any child's
	var chubby: bool = str(o.get("build", "")) == "chubby"
	if chubby:
		torso_k *= Vector2(1.45, 1.55)
		limb_extra *= 1.3
	var limb_k := {}
	var segments := {}
	for pair in [["upperarm_l", "lowerarm_l", 0.8], ["upperarm_r", "lowerarm_r", 0.8], ["lowerarm_l", "hand_l", 0.86], ["lowerarm_r", "hand_r", 0.86], ["thigh_l", "calf_l", 0.9], ["thigh_r", "calf_r", 0.9], ["calf_l", "foot_l", 0.9], ["calf_r", "foot_r", 0.9], ["neck_01", "Head", 0.9]]:
		var a_i := skeleton.find_bone(pair[0])
		var b_i := skeleton.find_bone(pair[1])
		if a_i >= 0 and b_i >= 0:
			segments[a_i] = [skeleton.get_bone_global_rest(a_i).origin, skeleton.get_bone_global_rest(b_i).origin]
			limb_k[a_i] = float(pair[2]) * limb_extra
	var torso_bones := {}
	for b in skeleton.get_bone_count():
		var n := skeleton.get_bone_name(b)
		if n == "pelvis" or n.begins_with("spine") or n.begins_with("clavicle"):
			torso_bones[b] = true
	var head_bone := skeleton.find_bone("Head")
	var face := _face_frame(skeleton)
	var tunic: float = float(o.get("tunic", 0.0))
	var neck_i := skeleton.find_bone("neck_01")
	var neck_pos: Vector3 = skeleton.get_bone_global_rest(neck_i).origin if neck_i >= 0 else Vector3.ZERO
	var head_y: float = skeleton.get_bone_global_rest(head_bone).origin.y if head_bone >= 0 else neck_pos.y
	var collar := Vector2(neck_pos.y - 0.03 * mesh.get_aabb().size.y, lerpf(neck_pos.y, head_y, 0.42))
	var out := ArrayMesh.new()
	for sfc in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(sfc)
		for ci in [Mesh.ARRAY_CUSTOM0, Mesh.ARRAY_CUSTOM1, Mesh.ARRAY_CUSTOM2, Mesh.ARRAY_CUSTOM3]:
			arrays[ci] = null
		var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var nrm: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var per := bones.size() / maxi(verts.size(), 1)
		var colours := PackedColorArray()
		colours.resize(verts.size())
		var aabb := mesh.get_aabb()
		var bands := {}
		if smooth > 0.0:
			bands = _torso_bands(verts, bones, weights, per, torso_bones, aabb.get_center())
		# limb cross-sections: the mean radius of each limb slice, so biceps, calves
		# and forearm cords can be pulled toward a plain round limb
		var dom_bone := PackedInt32Array()
		var dom_w := PackedFloat32Array()
		var limb_sum := {}
		if smooth > 0.0:
			dom_bone.resize(verts.size())
			dom_w.resize(verts.size())
			for v in verts.size():
				var best_w := 0.0
				var best_b := -1
				for k in per:
					var w := weights[v * per + k]
					if w > best_w:
						best_w = w
						best_b = bones[v * per + k]
				dom_bone[v] = -1
				if best_w >= 0.55 and segments.has(best_b):
					var sg: Array = segments[best_b]
					var ab: Vector3 = sg[1] - sg[0]
					var t_seg := clampf((verts[v] - sg[0]).dot(ab) / maxf(ab.length_squared(), 0.000001), 0.0, 1.0)
					var key := best_b * 16 + int(t_seg * 8.0)
					var acc: Array = limb_sum.get(key, [0.0, 0])
					acc[0] += (verts[v] - (sg[0] + ab * t_seg)).length()
					acc[1] += 1
					limb_sum[key] = acc
					dom_bone[v] = best_b
					dom_w[v] = clampf((best_w - 0.55) / 0.35, 0.0, 1.0)
		for v in verts.size():
			var c := Color(0, 0, 0, 0)
			for k in per:
				var w := weights[v * per + k]
				if w > 0.0:
					var bc: Color = region.get(bones[v * per + k], Color(0, 0, 0, 0))
					c += bc * w
			var p := verts[v]
			var moved := p
			for k in per:
				var w := weights[v * per + k]
				if w <= 0.0:
					continue
				var bone := bones[v * per + k]
				if torso_bones.has(bone):
					moved += Vector3((p.x - aabb.get_center().x) * (torso_k.x - 1.0), 0.0, (p.z - aabb.get_center().z) * (torso_k.y - 1.0)) * w
				elif segments.has(bone):
					var seg: Array = segments[bone]
					var q := Geometry3D.get_closest_point_to_segment(p, seg[0], seg[1])
					moved += (p - q) * (float(limb_k[bone]) - 1.0) * w
			if smooth > 0.0 and dom_bone[v] >= 0:
				# round the limb: radius toward the slice mean, normal toward the axis
				var sg: Array = segments[dom_bone[v]]
				var ab: Vector3 = sg[1] - sg[0]
				var t_seg := clampf((p - sg[0]).dot(ab) / maxf(ab.length_squared(), 0.000001), 0.0, 1.0)
				var radial: Vector3 = p - (sg[0] + ab * t_seg)
				var r := radial.length()
				var acc: Array = limb_sum[dom_bone[v] * 16 + int(t_seg * 8.0)]
				if r > 0.0005:
					var dir := radial / r
					var sm := smooth * dom_w[v]
					moved += dir * (float(acc[0]) / float(acc[1]) - r) * 0.9 * sm * float(limb_k[dom_bone[v]])
					nrm[v] = nrm[v].lerp(dir, 0.85 * sm).normalized()
			if is_child:
				var hw := 0.0
				for k in per:
					if int(bones[v * per + k]) == head_bone:
						hw += weights[v * per + k]
				if hw > 0.0:
					moved = _child_head(moved, hw, face)
			if smooth > 0.0:
				# soften the sculpted chest, abs and back: blend torso normals toward
				# a smooth cylinder so the shirt shows no muscle definition
				var tw := 0.0
				for k in per:
					if torso_bones.has(int(bones[v * per + k])):
						tw += weights[v * per + k]
				if tw > 0.0:
					var radial := Vector3(p.x - aabb.get_center().x, 0.0, (p.z - aabb.get_center().z) * 1.3).normalized()
					nrm[v] = nrm[v].lerp(radial, 0.85 * tw * smooth).normalized()
					var band: Array = bands.get(int(p.y * 40.0), [])
					if band.size() == 3:
						# replace sculpted pecs/abs/shoulder blades with a smooth ellipse
						var ex: float = clampf((p.x - aabb.get_center().x) / maxf(band[0], 0.01), -1.0, 1.0)
						var depth: float = float(band[1]) if p.z > aabb.get_center().z else float(band[2])
						var smooth_z: float = aabb.get_center().z + signf(p.z - aabb.get_center().z) * depth * sqrt(1.0 - ex * ex) * torso_k.y
						moved.z = lerpf(moved.z, smooth_z, 0.8 * tw * smooth)
			if chubby and moved.z > aabb.get_center().z:
				# the belly: the front of the trunk swells around the waist
				var tb := (p.y - aabb.position.y) / aabb.size.y
				var tw2 := 0.0
				for k in per:
					if torso_bones.has(int(bones[v * per + k])):
						tw2 += weights[v * per + k]
				moved.z += 0.045 * smoothstep(0.36, 0.46, tb) * (1.0 - smoothstep(0.52, 0.62, tb)) * clampf(tw2, 0.0, 1.0)
			verts[v] = moved
			var t := (p.y - aabb.position.y) / aabb.size.y
			# shirt hem: cover the waist band
			if t > 0.5 and t < 0.6 and c.g > 0.3:
				c.r = maxf(c.r, smoothstep(0.52, 0.58, t))
			# áo dài (outfit "tunic", 3c Task 3): a low mandarin collar round
			# the base of the neck, in the tunic colour
			if tunic > 0.0 and p.y > collar.x and p.y < collar.y and Vector2(p.x - neck_pos.x, p.z - neck_pos.z).length() < 0.075 * aabb.size.y:
				c.r = 1.0
				c.g = 0.0
			# red scarf (khăn quàng đỏ): a band round the collar, a knot at the
			# front and two tails hanging down in a V
			if o.scarf and c.r > 0.3:
				var hx := p.x - aabb.get_center().x
				var hz := p.z - aabb.get_center().z
				var H := aabb.size.y
				var front := hz > 0.0
				var ring := Vector2(hx, hz * 1.2).length() < 0.075 * H
				var band := t > 0.822 and t < 0.842 and ring
				var knot := front and t > 0.8 and t <= 0.826 and absf(hx) < 0.022 * H * (0.6 + 0.4 * (t - 0.8) / 0.026)
				var tails := false
				if front and t > 0.715 and t <= 0.81:
					var drop := (0.81 - t) / 0.095
					for side in [-1.0, 1.0]:
						if absf(hx - side * (0.006 + drop * 0.028) * H) < 0.015 * H * (1.0 - drop * 0.3):
							tails = true
				if band or knot or tails:
					c.a = 1.0
					c.r = 0.0
			colours[v] = c
		arrays[Mesh.ARRAY_COLOR] = colours
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = nrm
		arrays[Mesh.ARRAY_TANGENT] = null
		var flags := mesh.surface_get_format(sfc) & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS
		out.add_surface_from_arrays(mesh.surface_get_primitive_type(sfc), arrays, [], {}, flags)
		var src := mesh.surface_get_material(sfc) as BaseMaterial3D
		var m := ShaderMaterial.new()
		m.shader = person_shader
		if src != null:
			m.set_shader_parameter("skin_albedo", src.albedo_texture)
			if smooth <= 0.0: # the skin normal map carries the sculpted muscle relief
				m.set_shader_parameter("skin_normal", src.normal_texture)
			m.set_shader_parameter("skin_rough", src.roughness_texture)
		var skin: Color = o.skin
		# the texture is already a warm tan; nudge it toward the source tone
		m.set_shader_parameter("skin_tint", Color(1.0, 1.0, 1.0).lerp(Color(skin.r / 0.85, skin.g / 0.68, skin.b / 0.54), 0.25))
		m.set_shader_parameter("shirt_color", realism._adjust(o.shirt, 0.75, 0.86))
		m.set_shader_parameter("pants_color", realism._adjust(o.pants, 0.75, 0.8))
		m.set_shader_parameter("shoe_color", realism._adjust(o.shoe, 0.7, 0.6))
		m.set_shader_parameter("albedo_layers", realism.albedo_layers)
		m.set_shader_parameter("pack_layers", realism.pack_layers)
		out.surface_set_material(sfc, m)
	mi.mesh = out


# Áo dài (outfit "tunic" = hem length as a fraction of the leg, 3c Task 3):
# the painted body carries the fitted top, long sleeves and collar; this adds
# the two long panels (tà trước, tà sau) that fall from the waist over the
# trousers, split at the sides. They hang from the pelvis (rigid, which suits
# a standing wearer) and use the body's own cloth shader, painted as shirt.
func _add_tunic_panels(body_mesh: MeshInstance3D, skeleton: Skeleton3D, o: Dictionary) -> void:
	var pelvis := skeleton.find_bone("pelvis")
	if pelvis < 0:
		return
	var mesh := body_mesh.mesh as ArrayMesh
	var aabb := mesh.get_aabb()
	var H := aabb.size.y
	var P := skeleton.get_bone_global_rest(pelvis).origin
	var leg_bones := {}
	for b in skeleton.get_bone_count():
		var n := skeleton.get_bone_name(b)
		if n == "pelvis" or n.begins_with("thigh") or n.begins_with("calf"):
			leg_bones[b] = true
	var rows := 12
	var cols := 8
	var y_top := P.y + 0.035 * H
	var y_bot := P.y - clampf(float(o.tunic), 0.2, 0.95) * (P.y - aabb.position.y)
	# per row of the panels: the legs' half width, front and back under it
	var band_hw: Array = []
	var band_front: Array = []
	var band_back: Array = []
	for r in rows + 1:
		band_hw.append(0.0)
		band_front.append(-INF)
		band_back.append(INF)
	for sfc in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(sfc)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		var per := bones.size() / maxi(verts.size(), 1)
		for v in verts.size():
			var p := verts[v]
			if p.y > y_top + 0.02 * H or p.y < y_bot:
				continue
			var lw := 0.0
			for k in per:
				if leg_bones.has(int(bones[v * per + k])):
					lw += weights[v * per + k]
			if lw < 0.9:
				continue # hands and forearms hang beside the hips
			var r := clampi(int(round((y_top - p.y) / (y_top - y_bot) * rows)), 0, rows)
			band_hw[r] = maxf(band_hw[r], absf(p.x - P.x))
			band_front[r] = maxf(band_front[r], p.z)
			band_back[r] = minf(band_back[r], p.z)
	# fill empty rows from their neighbours
	for r in rows + 1:
		if band_front[r] == -INF:
			var src := r - 1 if r > 0 else r + 1
			band_hw[r] = band_hw[src] if src <= rows else 0.0
			band_front[r] = band_front[src] if src <= rows else P.z
			band_back[r] = band_back[src] if src <= rows else P.z
	if band_hw[0] <= 0.0:
		return
	var margin := 0.018 * H
	# cloth falls from the widest point: each row is at least halfway out to
	# the widest point above it (no fabric tucked in behind the knees)
	var hips: float = band_hw.max()
	# skinned like the body (a default skin from the skeleton's rest, as
	# for hair): the waist follows the pelvis, lower rows the thigh on
	# their side, so the panels move with the stance
	var bone_p := pelvis
	var bone_l := skeleton.find_bone("thigh_l")
	var bone_r := skeleton.find_bone("thigh_r")
	var xl: float = skeleton.get_bone_global_rest(bone_l).origin.x if bone_l >= 0 else P.x + 0.1
	var xr: float = skeleton.get_bone_global_rest(bone_r).origin.x if bone_r >= 0 else P.x - 0.1
	var st_out := SurfaceTool.new()
	st_out.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_in := SurfaceTool.new()
	st_in.begin(Mesh.PRIMITIVE_TRIANGLES)
	for side in [1.0, -1.0]: # front panel (tà trước, +z), back panel (tà sau, -z)
		var grid: Array = []
		var skin: Array = []
		var extreme := P.z
		for r in rows + 1:
			var fv := float(r) / float(rows)
			var y := lerpf(y_top, y_bot, fv)
			var gap := margin * lerpf(0.85, 1.15, fv) # snug at the waist, clear of the thighs
			var own: float = (band_front[r] + gap) if side > 0.0 else (band_back[r] - gap)
			if r == 0:
				extreme = own
			extreme = maxf(extreme, own) if side > 0.0 else minf(extreme, own)
			var face_z := lerpf(own, extreme, 0.6)
			var half := maxf(hips * lerpf(0.9, 0.94, fv), float(band_hw[r]) + gap) * lerpf(1.0, 1.05, fv)
			var row: Array = []
			var row_w: Array = []
			var legs_share := smoothstep(0.0, 0.4, fv)
			for c in cols + 1:
				var fu := float(c) / float(cols) * 2.0 - 1.0
				var bulge := sqrt(maxf(0.0, 1.0 - fu * fu * 0.8))
				var z: float = P.z + (face_z - P.z) * lerpf(0.5, 1.0, bulge)
				var x := P.x + fu * half
				row.append(Vector3(x, y, z))
				var toward_l := smoothstep(0.0, 1.0, clampf((x - xr) / maxf(absf(xl - xr), 0.001) * signf(xl - xr + 0.0001), 0.0, 1.0))
				row_w.append([1.0 - legs_share, legs_share * toward_l, legs_share * (1.0 - toward_l)])
			grid.append(row)
			skin.append(row_w)
		for r in rows:
			for c in cols:
				var pts := [grid[r][c], grid[r][c + 1], grid[r + 1][c + 1], grid[r + 1][c]]
				var ws := [skin[r][c], skin[r][c + 1], skin[r + 1][c + 1], skin[r + 1][c]]
				var out_dir := Vector3(0.0, 0.0, side)
				var uv := [Vector2(float(c) / cols, float(r) / rows), Vector2(float(c + 1) / cols, float(r) / rows), Vector2(float(c + 1) / cols, float(r + 1) / rows), Vector2(float(c) / cols, float(r + 1) / rows)]
				_panel_quad(st_out, pts, uv, ws, [bone_p, bone_l, bone_r], out_dir)
				_panel_quad(st_in, pts, uv, ws, [bone_p, bone_l, bone_r], -out_dir)
	st_out.generate_normals()
	st_in.generate_normals()
	var panel_mesh := st_out.commit()
	st_in.commit(panel_mesh)
	var panels := MeshInstance3D.new()
	panels.name = "Ao dai panels"
	panels.mesh = panel_mesh
	var mat := body_mesh.mesh.surface_get_material(0)
	for sfc in panel_mesh.get_surface_count():
		panels.set_surface_override_material(sfc, mat)
	skeleton.add_child(panels)
	panels.skeleton = NodePath("..")


# One quad of a tunic panel, wound clockwise toward `outward`: vertex colour
# r = 1 (the shirt region of the person shader), skinned to `bones` (pelvis,
# thigh_l, thigh_r) with each corner's weights.
func _panel_quad(st: SurfaceTool, pts: Array, uvs: Array, ws: Array, bones: Array, outward: Vector3) -> void:
	for tri in [[0, 1, 2], [0, 2, 3]]:
		var i0: int = tri[0]
		var i1: int = tri[1]
		var i2: int = tri[2]
		var a: Vector3 = pts[i0]
		var b: Vector3 = pts[i1]
		var c: Vector3 = pts[i2]
		if (a - c).cross(a - b).dot(outward) < 0.0:
			var t := i1
			i1 = i2
			i2 = t
		for i in [i0, i1, i2]:
			var w: Array = ws[i]
			st.set_color(Color(1.0, 0.0, 0.0, 0.0))
			st.set_uv(uvs[i] * Vector2(0.35, 0.6))
			st.set_bones(PackedInt32Array([maxi(int(bones[0]), 0), maxi(int(bones[1]), 0), maxi(int(bones[2]), 0), 0]))
			st.set_weights(PackedFloat32Array([float(w[0]), float(w[1]), float(w[2]), 0.0]))
			st.add_vertex(pts[i])


# ---------------------------------------------------------------- driving

func play(rig: Dictionary, anim: String, speed: float = 1.0) -> void:
	var player: AnimationPlayer = rig.get("anim")
	if player == null:
		return
	if not player.has_animation(anim) and CLIP_FALLBACK.has(anim):
		anim = CLIP_FALLBACK[anim]
	if not player.has_animation(anim) and rig.get("meshy", false):
		anim = "Idle" # the player's Meshy set has no such clip
	if rig.get("current", "") != anim:
		rig.current = anim
		player.play(anim, 0.25)
	player.speed_scale = speed
