extends SceneTree
# Scene bake: boots the game exactly like the game does (Main.tscn ->
# SceneRebuilder builds the whole world at runtime from assets/scene.json),
# pins the clock to 09:00 by day, lets it settle, then copies the built world
# into a plain, script-free scene the Godot EDITOR can open and look around:
#
#   res://baked/Baked.tscn   (nodes only; root "BakedWorld")
#   res://baked/res/*.res    (runtime-built meshes, MultiMeshes, materials,
#                             shaders, textures, texture arrays; binary, zstd)
#
# Usage (the GPU window stays off-screen):
#   Godot_v4.7.2-stable_win64_console.exe --position -4000,-4000 --path .
#       --script res://tools/BakeScene.gd -- [--fresh] [--no-grass] [--grass]
#       [--collision] [--settle N] [--out res://baked/Baked.tscn]
#
#   --no-grass   also skip the ground-cover MultiMeshes (grass tufts, ferns,
#                leaf litter, garden grass) so the editor stays light
#   --grass      include the finest streamed grass chunks (RealismGrass),
#                which are omitted by default (only the chunks around the
#                spawn camera exist anyway)
#   --collision  keep StaticBody3D + CollisionShape3D (off by default: the
#                editor draws a gizmo for every heightmap/concave shape)
#   --settle N   frames to wait after the build (default 60)
#
# --fresh is always used: if it is missing the tool re-launches itself with
# it, so the save file (user://save.json) is never read nor written.
#
# Editing Baked.tscn has NO effect on the game: the game still builds its
# world at runtime from assets/scene.json.

const DEFAULT_OUT := "res://baked/Baked.tscn"
const DEFAULT_RES_DIR := "res://baked/res/"
var RES_DIR := DEFAULT_RES_DIR # <out dir>/res/ for Baked.tscn, <out dir>/<name>_res/ otherwise

# classes dropped with their whole subtree
const SKIP_TREE := ["CanvasItem", "CanvasLayer", "Viewport", "AnimationMixer", "Timer",
	"AudioStreamPlayer", "AudioStreamPlayer3D", "AudioListener3D", "Camera3D", "RayCast3D",
	"ShapeCast3D", "NavigationAgent3D", "NavigationRegion3D", "NavigationObstacle3D",
	"NavigationLink3D", "VisibleOnScreenNotifier3D", "HTTPRequest", "SkeletonModifier3D",
	"SkeletonIK3D", "Area3D", "PhysicalBone3D", "RemoteTransform3D", "SpringArm3D",
	"MultiplayerSpawner", "MultiplayerSynchronizer", "ResourcePreloader", "Joint3D",
	"XRNode3D", "XROrigin3D"]
# physics bodies become plain Node3D (keeps the transform and visual children)
const BODY_CLASSES := ["CharacterBody3D", "RigidBody3D", "AnimatableBody3D", "VehicleBody3D",
	"StaticBody3D", "PhysicsBody3D", "CollisionObject3D"]
# nodes that are worth keeping even without children
const VISUAL_CLASSES := ["VisualInstance3D", "WorldEnvironment", "Skeleton3D"]
# built-in resources of these classes go to res://baked/res/*.res
const EXTERNAL_CLASSES := ["Mesh", "MultiMesh", "Material", "Shader", "Texture", "Shape3D"]
# ground cover (skipped by --no-grass): name patterns of MultiMesh holders
const COVER_RE := "(?i)(grass|tuft|fern|leaves|litter|clover|weed|moss)"

var opt_no_grass := false
var opt_fine_grass := false
var opt_collision := false
var opt_settle := 60
var opt_out := DEFAULT_OUT

var skipped := {} # category -> count
var class_count := {} # baked class -> count
var node_total := 0
var saved_res := {} # instance id -> path
var res_hint := {} # instance id -> node name hint
var res_counter := {} # prefix -> next index
var res_visited := {}
var unsavable := {} # class -> count
var reused_paths := {} # path -> true (existing res:// files referenced)
var sub_meshes := [] # deferred imported-file meshes: {src, dst, mats}


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var xi := args.find("--extract-sub")
	if xi >= 0:
		quit(_extract_sub(args[xi + 1]))
		return
	if not ("--fresh" in args):
		_relaunch(args)
		return
	for i in args.size():
		match args[i]:
			"--no-grass": opt_no_grass = true
			"--grass": opt_fine_grass = true
			"--collision": opt_collision = true
			"--settle": opt_settle = int(args[i + 1]) if i + 1 < args.size() else opt_settle
			"--out": opt_out = args[i + 1] if i + 1 < args.size() else opt_out
	if opt_out != DEFAULT_OUT:
		RES_DIR = "%s/%s_res/" % [opt_out.get_base_dir(), opt_out.get_file().get_basename()]
	var t0 := Time.get_ticks_msec()
	var packed = load("res://Main.tscn")
	if packed == null:
		push_error("BAKE: cannot load Main.tscn (a concurrent edit? retry)")
		quit(2)
		return
	var scene = packed.instantiate()
	root.add_child(scene) # SceneRebuilder._ready builds everything synchronously
	current_scene = scene
	if scene.get("player") == null or scene.get("realism") == null:
		push_error("BAKE: the world did not build (SCENE READY missing: a script error? retry)")
		quit(3)
		return
	print("BAKE: world built in %d ms" % (Time.get_ticks_msec() - t0))
	await _frames(20)
	_pin_morning(scene)
	await _frames(opt_settle)
	if scene.get("school") != null and scene.school.has_method("_update_presence"):
		scene.school._update_presence(true)
		await _frames(20)
	print("BAKE: settled, copying")
	await _bake(scene)
	scene.queue_free() # tidy exit (--fresh: the game never saves on the way out)
	await _frames(3)
	quit(0)


# Re-launch with --fresh so the game never touches the save file.
func _relaunch(args: PackedStringArray) -> void:
	var a := PackedStringArray(["--position", "-4000,-4000", "--path", ProjectSettings.globalize_path("res://"),
		"--script", "res://tools/BakeScene.gd", "--"])
	a.append_array(args)
	a.append("--fresh")
	print("BAKE: re-launching with --fresh")
	var out := []
	var code := OS.execute(OS.get_executable_path(), a, out, true, false)
	for o in out:
		printraw(o)
	quit(code)


# 09:00 local today, day lighting settled (same as CaptureViews at=09:00).
func _pin_morning(scene) -> void:
	if scene.has_method("_set_time"):
		scene._set_time(false)
	var today: Dictionary = Time.get_date_dict_from_system()
	var clock = scene.get("clock")
	if clock != null:
		clock.override_unix = Time.get_unix_time_from_datetime_dict({"year": today.year, "month": today.month, "day": today.day, "hour": 9, "minute": 0, "second": 0}) - Time.get_time_zone_from_system().bias * 60.0
		clock.preview = -1
	var combat = scene.get("combat")
	if combat != null and "invulnerable_until" in combat:
		combat.invulnerable_until = 1e9
	var realism = scene.get("realism")
	if realism != null and "night_blend" in realism:
		realism.night_blend = 0.0


func _frames(count: int) -> void:
	for i in count:
		await process_frame


# --- copy -------------------------------------------------------------------

func _is_any(n: Object, classes: Array) -> bool:
	for c in classes:
		if n.is_class(c):
			return true
	return false


func _skip(cat: String) -> void:
	skipped[cat] = skipped.get(cat, 0) + 1


func _script_path(n: Node) -> String:
	var s = n.get_script()
	return s.resource_path if s != null else ""


# Why a node (and its subtree) is left out, or "" to keep it.
func _skip_reason(n: Node) -> String:
	if _is_any(n, SKIP_TREE):
		if n is CanvasLayer or n is Control or n is CanvasItem:
			return "HUD/UI (CanvasLayer/Control/2D)"
		if n is AnimationMixer:
			return "AnimationPlayer/AnimationTree"
		if n is Camera3D:
			return "Camera3D"
		if n is Area3D:
			return "Area3D triggers"
		if n is SkeletonModifier3D or n.is_class("SkeletonIK3D"):
			return "skeleton modifiers/IK"
		return "runtime helpers (%s)" % n.get_class()
	if (n is CollisionShape3D or n is CollisionPolygon3D):
		var p := n.get_parent()
		if not opt_collision or not (p is StaticBody3D):
			return "collision shapes"
	if n is MultiMeshInstance3D:
		var p2 := n.get_parent()
		if n.name.begins_with("Grass ") and p2 != null and _script_path(p2).ends_with("RealismGrass.gd"):
			if not opt_fine_grass:
				return "fine streamed grass (RealismGrass)"
		elif opt_no_grass:
			var re := RegEx.create_from_string(COVER_RE)
			if re.search(String(n.name)) != null:
				return "ground cover MultiMeshes (--no-grass)"
	return ""


func _target_class(n: Node) -> String:
	if _is_any(n, BODY_CLASSES):
		if n is StaticBody3D and opt_collision:
			return "StaticBody3D"
		return "Node3D"
	return n.get_class()


func _copy_props(src: Node, dst: Node, same_class: bool) -> void:
	var allowed := {}
	if not same_class:
		for p in ClassDB.class_get_property_list(dst.get_class()):
			allowed[p.name] = true
	var props := []
	for p in src.get_property_list():
		if not (p.usage & PROPERTY_USAGE_STORAGE):
			continue
		if p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE:
			continue
		var pn: String = p.name
		if pn == "script" or pn == "unique_name_in_owner" or pn.begins_with("metadata/"):
			continue
		if not same_class and not allowed.has(pn):
			continue
		props.append(pn)
	# two passes: dynamic properties (surface overrides, bones) need the
	# property they depend on (mesh, previous bone) to be set first
	for pass_i in 2:
		for pn in props:
			dst.set(pn, src.get(pn))


func _copy(src: Node) -> Node:
	var why := _skip_reason(src)
	if why != "":
		_skip(why)
		return null
	var cls := _target_class(src)
	var dst: Node = ClassDB.instantiate(cls)
	if dst == null:
		_skip("uninstantiable class %s" % cls)
		return null
	_copy_props(src, dst, cls == src.get_class())
	dst.name = src.name
	if src.get_script() != null:
		_skip("scripts stripped (node kept as %s)" % cls)
	if cls != src.get_class():
		_skip("physics bodies -> Node3D")
	for c in src.get_children():
		var cc := _copy(c)
		if cc != null:
			dst.add_child(cc)
	var keep := dst.get_child_count() > 0 or _is_any(dst, VISUAL_CLASSES) or dst is CollisionShape3D
	if dst is BoneAttachment3D and dst.get_child_count() == 0:
		keep = false
	if dst is GeometryInstance3D and _empty_geometry(dst):
		keep = false
	if not keep:
		dst.free()
		_skip("empty helper nodes (no visual content)")
		return null
	return dst


func _empty_geometry(g: GeometryInstance3D) -> bool:
	if g is MeshInstance3D:
		return g.mesh == null
	if g is MultiMeshInstance3D:
		return g.multimesh == null or g.multimesh.instance_count == 0 or g.multimesh.mesh == null
	return false


func _set_owner(n: Node, owner_node: Node) -> void:
	for c in n.get_children():
		c.owner = owner_node
		node_total += 1
		class_count[c.get_class()] = class_count.get(c.get_class(), 0) + 1
		_set_owner(c, owner_node)


# --- resources ----------------------------------------------------------------

func _is_builtin(r: Resource) -> bool:
	return r.resource_path == "" or r.resource_path.contains("::")


func _prefix(r: Resource) -> String:
	if r is MultiMesh: return "multimesh"
	if r is Mesh: return "mesh"
	if r is ShaderMaterial: return "shadermat"
	if r is Material: return "mat"
	if r is Shader: return "shader"
	if r is TextureLayered: return "texarray"
	if r is Texture: return "tex"
	if r is Shape3D: return "shape"
	return "res"


func _clean(s: String) -> String:
	var re := RegEx.create_from_string("[^A-Za-z0-9_]+")
	var t := re.sub(s, "_", true).strip_edges().trim_prefix("_").trim_suffix("_")
	return t.substr(0, 40)


func _walk_value(v, hint: String) -> void:
	if v is Resource:
		_walk_res(v, hint)
	elif v is Array:
		for e in v:
			_walk_value(e, hint)
	elif v is Dictionary:
		for k in v:
			_walk_value(v[k], hint)


# Post-order: children (textures, shaders, materials) are saved before the
# resource that references them, so each .res points at the others instead
# of embedding copies.
func _walk_res(r: Resource, hint: String) -> void:
	var id := r.get_instance_id()
	if res_visited.has(id):
		return
	res_visited[id] = true
	if not _is_builtin(r):
		reused_paths[r.resource_path] = true
		return # an existing res:// file (imported texture, .gdshader, .res)
	if r is Mesh and r.resource_path.contains("::"):
		_defer_sub_mesh(r)
		return
	if r is ArrayMesh: # its surface arrays would be read back from the GPU: walk the materials only
		for s in r.get_surface_count():
			var m = r.surface_get_material(s)
			if m != null:
				_walk_res(m, hint)
		if r.shadow_mesh != null:
			_walk_res(r.shadow_mesh, hint)
	else:
		for p in r.get_property_list():
			if not (p.usage & PROPERTY_USAGE_STORAGE):
				continue
			if p.name == "script" or not (p.type in [TYPE_OBJECT, TYPE_ARRAY, TYPE_DICTIONARY]):
				continue
			_walk_value(r.get(p.name), hint)
	if not _is_any(r, EXTERNAL_CLASSES):
		return # small (Environment, Sky, Skin, Curve...): embedded in the .tscn
	if r is ViewportTexture:
		unsavable["ViewportTexture"] = unsavable.get("ViewportTexture", 0) + 1
		return
	var pre := _prefix(r)
	var idx: int = res_counter.get(pre, 0)
	res_counter[pre] = idx + 1
	var path := "%s%s_%04d_%s.res" % [RES_DIR, pre, idx, _clean(hint)]
	var err := ResourceSaver.save(r, path, ResourceSaver.FLAG_COMPRESS)
	if err != OK:
		unsavable[r.get_class()] = unsavable.get(r.get_class(), 0) + 1
		push_warning("BAKE: could not save %s (%s) -> %s: %d" % [r.get_class(), hint, path, err])
		return
	r.take_over_path(path)
	saved_res[id] = path
	if saved_res.size() % 500 == 0:
		print("BAKE: ... %d resources saved" % saved_res.size())


# A mesh that is a sub-resource of an imported file (GLB meshes: path
# "res://assets/models/X.glb::ArrayMesh_id"). Saving it here would read every
# vertex buffer back from the GPU (~30-250 ms per mesh, thousands of meshes),
# so it is only given its final path here; a headless child process
# (--extract-sub) reloads the same sub-resource from the imported file on the
# CPU, re-applies the surface materials the game assigned at runtime, and
# writes it. The names are deterministic: sub_<file>_<sub-id>.res.
func _defer_sub_mesh(m: Mesh) -> void:
	var src := m.resource_path
	var mats := []
	for s in m.get_surface_count():
		var mat = m.surface_get_material(s)
		if mat != null:
			_walk_res(mat, "")
			mats.append(mat.resource_path if not _is_builtin(mat) else "")
		else:
			mats.append("")
	var base := src.get_slice("::", 0).get_file().get_basename()
	var dst := "%ssub_%s_%s.res" % [RES_DIR, _clean(base), _clean(src.get_slice("::", 1))]
	sub_meshes.append({"src": src, "dst": dst, "mats": mats})
	m.take_over_path(dst)
	saved_res[m.get_instance_id()] = dst


# Child process (headless): write the deferred sub-resource meshes.
func _extract_sub(list_path: String) -> int:
	var f := FileAccess.open(list_path, FileAccess.READ)
	if f == null:
		push_error("EXTRACT: no list " + list_path)
		return 1
	var entries: Array = JSON.parse_string(f.get_as_text())
	f.close()
	var by_base := {}
	for e in entries:
		var base: String = e.src.get_slice("::", 0)
		if not by_base.has(base):
			by_base[base] = []
		by_base[base].append(e)
	var ok := 0
	var fail := 0
	for base in by_base:
		var found := {}
		var top = load(base)
		_collect_meshes(top, found, {})
		for e in by_base[base]:
			var m: Mesh = found.get(e.src)
			if m == null:
				push_error("EXTRACT: %s not found in %s" % [e.src, base])
				fail += 1
				continue
			var mats: Array = e.mats
			for s in mini(mats.size(), m.get_surface_count()):
				m.surface_set_material(s, load(mats[s]) if mats[s] != "" else null)
			if ResourceSaver.save(m, e.dst, ResourceSaver.FLAG_COMPRESS) != OK:
				push_error("EXTRACT: cannot save " + e.dst)
				fail += 1
			else:
				ok += 1
	print("EXTRACT: %d sub-resource meshes written, %d failed" % [ok, fail])
	return 0 if fail == 0 else 1


func _collect_meshes(v, found: Dictionary, seen: Dictionary) -> void:
	if v is Resource:
		if seen.has(v.get_instance_id()):
			return
		seen[v.get_instance_id()] = true
		if v is Mesh:
			found[v.resource_path] = v
			if v is ArrayMesh and v.shadow_mesh != null:
				_collect_meshes(v.shadow_mesh, found, seen)
			return
		if v is PackedScene:
			_collect_meshes(v._bundled, found, seen)
			return
		for p in v.get_property_list():
			if (p.usage & PROPERTY_USAGE_STORAGE) and p.name != "script" and p.type in [TYPE_OBJECT, TYPE_ARRAY, TYPE_DICTIONARY]:
				_collect_meshes(v.get(p.name), found, seen)
	elif v is Array:
		for e in v:
			_collect_meshes(e, found, seen)
	elif v is Dictionary:
		for k in v:
			_collect_meshes(v[k], found, seen)


func _walk_nodes(n: Node) -> void:
	for p in n.get_property_list():
		if not (p.usage & PROPERTY_USAGE_STORAGE):
			continue
		if p.name == "script" or not (p.type in [TYPE_OBJECT, TYPE_ARRAY, TYPE_DICTIONARY]):
			continue
		_walk_value(n.get(p.name), String(n.name))
	for c in n.get_children():
		_walk_nodes(c)


func _clear_res_dir() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(RES_DIR))
	var d := DirAccess.open(RES_DIR)
	if d == null:
		return
	for f in d.get_files():
		if f.ends_with(".res") or f.ends_with(".res.uid") or f.ends_with(".tmp"):
			d.remove(f)


func _file_size(path: String) -> int:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return 0
	var s := f.get_length()
	f.close()
	return s


func _mb(b: int) -> String:
	return "%.1f MB" % (float(b) / 1048576.0)


func _bake(scene: Node3D) -> void:
	var t0 := Time.get_ticks_msec()
	var baked := Node3D.new()
	baked.name = "BakedWorld"
	baked.transform = scene.transform
	for c in scene.get_children():
		var cc := _copy(c)
		if cc != null:
			baked.add_child(cc)
	if scene.get_script() != null:
		_skip("scripts stripped (node kept as Node3D)")
	_set_owner(baked, baked)
	print("BAKE: copied %d nodes in %d ms" % [node_total, Time.get_ticks_msec() - t0])
	_clear_res_dir()
	t0 = Time.get_ticks_msec()
	_walk_nodes(baked)
	print("BAKE: saved %d resources in %d ms" % [saved_res.size(), Time.get_ticks_msec() - t0])
	var ps := PackedScene.new()
	var err := ps.pack(baked)
	if err != OK:
		push_error("BAKE: pack failed: %d" % err)
		quit(4)
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(opt_out.get_base_dir()))
	err = ResourceSaver.save(ps, opt_out)
	if err != OK:
		push_error("BAKE: save %s failed: %d" % [opt_out, err])
		quit(5)
		return
	baked.free()
	_run_extract()
	_summary()


func _run_extract() -> void:
	var list_path := RES_DIR + "sub_meshes.json"
	var f := FileAccess.open(list_path, FileAccess.WRITE)
	f.store_string(JSON.stringify(sub_meshes, "	"))
	f.close()
	var t0 := Time.get_ticks_msec()
	var a := PackedStringArray(["--headless", "--path", ProjectSettings.globalize_path("res://"),
		"--script", "res://tools/BakeScene.gd", "--", "--extract-sub", list_path])
	var out := []
	var code := OS.execute(OS.get_executable_path(), a, out, true, false)
	for o in out:
		for line in String(o).split("
"):
			if line.begins_with("EXTRACT") or line.begins_with("ERROR") or line.begins_with("WARNING"):
				print("  [extract] ", line)
	print("BAKE: %d imported sub-resource meshes written by the headless child in %d ms (exit %d)" % [sub_meshes.size(), Time.get_ticks_msec() - t0, code])


func _summary() -> void:
	var scene_size := _file_size(opt_out)
	var res_total := 0
	var by_prefix := {}
	var biggest := []
	for id in saved_res:
		var p: String = saved_res[id]
		var s := _file_size(p)
		res_total += s
		var pre := p.get_file().get_slice("_", 0)
		var e: Array = by_prefix.get(pre, [0, 0])
		by_prefix[pre] = [e[0] + 1, e[1] + s]
		biggest.append([s, p])
	biggest.sort_custom(func(a, b): return a[0] > b[0])
	print("")
	print("==== BAKE SUMMARY ====")
	print("options: no_grass=%s fine_grass=%s collision=%s settle=%d" % [opt_no_grass, opt_fine_grass, opt_collision, opt_settle])
	print("output: %s  %s" % [opt_out, _mb(scene_size)])
	print("resources: %d files in %s  %s" % [saved_res.size(), RES_DIR, _mb(res_total)])
	for pre in by_prefix:
		print("  %-10s %5d files  %s" % [pre, by_prefix[pre][0], _mb(by_prefix[pre][1])])
	print("  largest:")
	for i in mini(8, biggest.size()):
		print("    %s  %s" % [_mb(biggest[i][0]), biggest[i][1].get_file()])
	print("existing res:// files reused: %d" % reused_paths.size())
	print("nodes: %d (under BakedWorld)" % node_total)
	var cls := class_count.keys()
	cls.sort_custom(func(a, b): return class_count[a] > class_count[b])
	for c in cls:
		print("  %-24s %d" % [c, class_count[c]])
	print("skipped / changed:")
	for k in skipped:
		print("  %-48s %d" % [k, skipped[k]])
	if not unsavable.is_empty():
		print("UNSAVABLE resources (left embedded or dropped): ", unsavable)
	print("BAKE DONE %s" % opt_out)
