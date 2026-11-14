shader_type spatial;
render_mode blend_add, unshaded, cull_disabled, depth_draw_never, shadows_disabled;
// Plasma for the energy beam and charge ball: bright core, turbulent halo
// flowing along the object's Y axis; values are HDR so the glow pass blooms.

uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform vec3 core_color : source_color = vec3(0.85, 0.95, 1.0);
uniform vec3 glow_color : source_color = vec3(0.15, 0.5, 1.0);
uniform float intensity = 5.0;
uniform float flow = 3.0;
uniform float fade = 1.0;

varying vec3 v_obj;

void vertex() {
	v_obj = VERTEX;
}

void fragment() {
	float facing = abs(dot(NORMAL, VIEW));
	float core = pow(facing, 4.0);
	float halo = pow(facing, 1.2);
	float ang = atan(v_obj.x, v_obj.z) * 0.159;
	float n = texture(noise_tex, vec2(v_obj.y * 0.06 - TIME * flow * 0.12, ang + TIME * 0.2)).r;
	float n2 = texture(noise_tex, vec2(v_obj.y * 0.17 - TIME * flow * 0.31, ang * 2.0 - TIME * 0.35)).g;
	float turb = smoothstep(0.2, 0.9, n * 0.6 + n2 * 0.6);
	vec3 c = glow_color * halo * (0.35 + turb * 1.4) + core_color * core * (1.2 + turb);
	ALBEDO = c * intensity * fade;
}
