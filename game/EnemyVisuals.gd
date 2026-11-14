extends RefCounted
# Procedural bodies for the outer world's small enemies (enemy zones pass,
# 2026-09-28): the beach crab and the paddy water snake. Built once per type
# and shared; the crab's legs are separate nodes Enemy animates, the snake
# slithers in its shader (a travelling sine wave along the body).

static var _crab_parts := {}
static var _snake_mesh: ArrayMesh
static var _snake_mat: ShaderMaterial

const SNAKE_SHADER := """
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
uniform vec3 back_col : source_color = vec3(0.24, 0.26, 0.12);
uniform vec3 band_col : source_color = vec3(0.1, 0.1, 0.06);
uniform vec3 belly_col : source_color = vec3(0.78, 0.72, 0.5);
uniform float speed = 1.0; // Enemy sets it from the snake's ground speed
instance uniform float phase = 0.0;
varying float v_along;
varying float v_up;
void vertex() {
	// the body runs from z = +0.3 (head) to z = -1.3 (tail tip)
	float along = clamp((0.3 - VERTEX.z) / 1.6, 0.0, 1.0);
	v_along = along;
	v_up = NORMAL.y;
	float amp = 0.16 * smoothstep(0.05, 0.35, along);
	VERTEX.x += sin(along * 9.0 - phase) * amp;
}
void fragment() {
	float band = step(0.72, fract(v_along * 14.0));
	vec3 top = mix(back_col, band_col, band * 0.85);
	vec3 col = mix(belly_col, top, smoothstep(-0.35, 0.25, v_up));
	ALBEDO = col;
	ROUGHNESS = 0.38;
	SPECULAR = 0.6;
}
"""


# The snake: a tapering tube (head swell at the front), lying on the ground.
static func snake() -> Node3D:
	if _snake_mesh == null:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var rings := 28
		var sides := 10
		var pts: Array = []
		for i in rings + 1:
			var t := float(i) / rings
			var z := 0.3 - 1.6 * t
			var r := 0.055 * (1.0 - t * 0.85)
			if t < 0.08: # the head: flattened, a little wider than the neck
				r = 0.058 + 0.012 * sin(t / 0.08 * PI)
			pts.append([z, r])
		for i in rings:
			for j in sides:
				var a0 := TAU * j / sides
				var a1 := TAU * (j + 1) / sides
				var quad: Array = []
				for c: Array in [[i, a0], [i + 1, a0], [i + 1, a1], [i, a1]]:
					var zr: Array = pts[c[0]]
					var ca: float = cos(c[1])
					var sa: float = sin(c[1])
					var n := Vector3(ca, sa * 1.3, 0.0).normalized()
					quad.append([Vector3(ca * zr[1] * 1.2, 0.05 + sa * zr[1] * 0.75, zr[0]), n])
				for k: int in [0, 2, 1, 0, 3, 2]:
					st.set_normal(quad[k][1])
					st.add_vertex(quad[k][0])
		_snake_mesh = st.commit()
		_snake_mat = ShaderMaterial.new()
		var sh := Shader.new()
		sh.code = SNAKE_SHADER
		_snake_mat.shader = sh
	var root := Node3D.new()
	root.name = "Snake"
	var mi := MeshInstance3D.new()
	mi.name = "Body"
	mi.mesh = _snake_mesh
	mi.material_override = _snake_mat
	root.add_child(mi)
	for side: float in [-1.0, 1.0]: # two yellow eyes
		var eye := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.012
		sm.height = 0.024
		sm.radial_segments = 8
		sm.rings = 4
		eye.mesh = sm
		var em := StandardMaterial3D.new()
		em.albedo_color = Color(0.9, 0.75, 0.2)
		em.roughness = 0.1
		eye.material_override = em
		eye.position = Vector3(0.04 * side, 0.09, 0.26)
		root.add_child(eye)
	return root


static func _crab_mats() -> Dictionary:
	if _crab_parts.is_empty():
		var shell := StandardMaterial3D.new()
		shell.albedo_color = Color(0.72, 0.28, 0.12)
		shell.roughness = 0.42
		shell.metallic_specular = 0.6
		shell.rim_enabled = true
		shell.rim = 0.25
		var leg := StandardMaterial3D.new()
		leg.albedo_color = Color(0.8, 0.42, 0.2)
		leg.roughness = 0.5
		var tip := StandardMaterial3D.new()
		tip.albedo_color = Color(0.2, 0.12, 0.08)
		tip.roughness = 0.3
		var body := SphereMesh.new()
		body.radius = 0.2
		body.height = 0.16
		body.radial_segments = 20
		body.rings = 8
		var seg := CapsuleMesh.new()
		seg.radius = 0.018
		seg.height = 0.2
		seg.radial_segments = 6
		seg.rings = 2
		var claw := SphereMesh.new()
		claw.radius = 0.065
		claw.height = 0.09
		claw.radial_segments = 12
		claw.rings = 6
		_crab_parts = {"shell": shell, "leg": leg, "tip": tip, "body": body, "seg": seg, "claw": claw}
	return _crab_parts


# The crab: a flat shell, eight jointed legs (Enemy swings the "Leg*" nodes
# as it scuttles), two big claws held up front (the "Claw*" nodes snap on a
# pinch). It walks sideways: Enemy turns this visual 90° to its heading.
static func crab() -> Node3D:
	var m := _crab_mats()
	var root := Node3D.new()
	root.name = "Crab"
	var body := MeshInstance3D.new()
	body.mesh = m.body
	body.material_override = m.shell
	body.position = Vector3(0.0, 0.16, 0.0)
	body.scale = Vector3(1.25, 1.0, 0.95)
	root.add_child(body)
	for side: float in [-1.0, 1.0]:
		for i in 4:
			var hip := Node3D.new()
			hip.name = "Leg%s%d" % ["L" if side < 0 else "R", i]
			hip.position = Vector3(0.18 * side, 0.15, 0.1 - i * 0.07)
			hip.rotation = Vector3(0.0, deg_to_rad(-20.0 + i * 14.0) * side, deg_to_rad(-35.0) * side)
			root.add_child(hip)
			var upper := MeshInstance3D.new()
			upper.mesh = m.seg
			upper.material_override = m.leg
			upper.rotation = Vector3(0.0, 0.0, PI * 0.5)
			upper.position = Vector3(0.09 * side, 0.0, 0.0)
			hip.add_child(upper)
			var lower := MeshInstance3D.new()
			lower.mesh = m.seg
			lower.material_override = m.leg
			lower.position = Vector3(0.2 * side, -0.07, 0.0)
			lower.rotation = Vector3(0.0, 0.0, deg_to_rad(20.0) * side)
			hip.add_child(lower)
		var arm := Node3D.new()
		arm.name = "Claw%s" % ("L" if side < 0 else "R")
		arm.position = Vector3(0.12 * side, 0.2, 0.17)
		root.add_child(arm)
		var fore := MeshInstance3D.new()
		fore.mesh = m.seg
		fore.material_override = m.leg
		fore.rotation = Vector3(PI * 0.5, 0.0, 0.0)
		fore.position = Vector3(0.0, 0.0, 0.06)
		arm.add_child(fore)
		var pincer := MeshInstance3D.new()
		pincer.mesh = m.claw
		pincer.material_override = m.shell
		pincer.position = Vector3(0.02 * side, 0.02, 0.16)
		pincer.scale = Vector3(0.8, 0.9, 1.3)
		arm.add_child(pincer)
		var finger := MeshInstance3D.new()
		finger.mesh = m.seg
		finger.material_override = m.tip
		finger.scale = Vector3(1.2, 0.5, 1.2)
		finger.rotation = Vector3(PI * 0.5, 0.0, 0.0)
		finger.position = Vector3(0.02 * side, 0.0, 0.24)
		arm.add_child(finger)
	for side: float in [-1.0, 1.0]: # eye stalks
		var stalk := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.018
		sm.height = 0.036
		stalk.mesh = sm
		stalk.material_override = m.tip
		stalk.position = Vector3(0.05 * side, 0.27, 0.12)
		root.add_child(stalk)
	return root


# Per-frame crab pose: legs paddle with ground speed, claws open on a windup
# and snap shut on the pinch.
static func animate_crab(visual: Node3D, t: float, speed: float, pinch: float) -> void:
	var k := clampf(speed / 2.5, 0.0, 1.0)
	for c in visual.get_children():
		var n: String = c.name
		if n.begins_with("Leg"):
			var side := -1.0 if n[3] == "L" else 1.0
			var i := int(n.substr(4))
			var ph := t * 14.0 + i * 1.6 + (0.0 if side < 0 else PI)
			(c as Node3D).rotation.z = deg_to_rad(-35.0 + sin(ph) * 16.0 * k) * side
			(c as Node3D).rotation.x = cos(ph) * 0.25 * k
		elif n.begins_with("Claw"):
			var side2 := -1.0 if n.ends_with("L") else 1.0
			(c as Node3D).rotation = Vector3(-0.3 - pinch * 0.6, (0.25 - pinch * 0.5) * side2, 0.0)
