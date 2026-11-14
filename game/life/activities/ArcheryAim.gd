extends MultiMeshInstance3D
# game/life/activities/ArcheryAim.gd — the dotted flight path shown while the
# bow is drawn (spec: Phần 1, cảm giác ngắm). predict() runs the arrow's own
# ballistic step (ArrowRules.step) until the first thing it hits; show() lays
# up to DOTS small unshaded dots along it, fading out, with a ring where it
# lands. Archery owns one and hides it when the bow is down.

const ArrowRules = preload("res://game/life/activities/ArrowRules.gd")

const DOTS := 24
const STEP := 0.05 # s between dots
const DOT_R := 0.03

var ring: MeshInstance3D


func _ready() -> void:
	name = "ArcheryAim"
	top_level = true
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var dot := SphereMesh.new()
	dot.radius = DOT_R
	dot.height = DOT_R * 2.0
	dot.radial_segments = 8
	dot.rings = 4
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	mat.no_depth_test = false
	dot.material = mat
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.mesh = dot
	multimesh.instance_count = DOTS
	multimesh.visible_instance_count = 0
	ring = MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.16
	torus.outer_radius = 0.2
	torus.rings = 24
	torus.ring_segments = 6
	var rm := StandardMaterial3D.new()
	rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rm.albedo_color = Color(1.0, 0.86, 0.45, 0.8)
	torus.material = rm
	ring.mesh = torus
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring.top_level = true
	ring.visible = false
	add_child(ring)
	visible = false


# The path from `from` at `vel` until the first hit (that point is the last
# one) or `steps` dots. `exclude` are RIDs the rays skip (the archer).
static func predict(from: Vector3, vel: Vector3, space: PhysicsDirectSpaceState3D, exclude: Array, steps := DOTS, dt := STEP) -> PackedVector3Array:
	var out := PackedVector3Array()
	var p := from
	var v := vel
	for i in steps:
		var r: Array = ArrowRules.step(p, v, dt)
		var q := PhysicsRayQueryParameters3D.create(p, r[0])
		q.exclude = exclude
		var res := space.intersect_ray(q) if space != null else {}
		if not res.is_empty():
			out.append(res.position)
			return out
		p = r[0]
		v = r[1]
		out.append(p)
	return out


# Lays the dots (the first `count` of `points`) and the landing ring.
func show_path(points: PackedVector3Array, count: int, landed: bool) -> void:
	var n := mini(count, mini(points.size(), DOTS))
	multimesh.visible_instance_count = n
	for i in n:
		multimesh.set_instance_transform(i, Transform3D(Basis.IDENTITY, points[i]))
		var a := lerpf(0.85, 0.15, float(i) / float(maxi(n - 1, 1)))
		multimesh.set_instance_color(i, Color(1.0, 0.95, 0.8, a))
	visible = n > 0
	ring.visible = landed and n == points.size() and n > 0
	if ring.visible:
		ring.global_position = points[n - 1] + Vector3(0.0, 0.03, 0.0)


func hide_path() -> void:
	visible = false
	ring.visible = false
