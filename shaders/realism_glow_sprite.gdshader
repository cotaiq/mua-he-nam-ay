shader_type spatial;
render_mode blend_add, unshaded, cull_disabled, depth_draw_never, shadows_disabled;
// Camera-facing soft glow (fireflies, sun motes, sparks).

uniform vec3 color : source_color = vec3(0.8, 1.0, 0.4);
uniform float intensity = 3.0;
uniform float flicker = 1.0;

void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(vec4(length(MODEL_MATRIX[0].xyz), 0, 0, 0), vec4(0, length(MODEL_MATRIX[1].xyz), 0, 0), vec4(0, 0, length(MODEL_MATRIX[2].xyz), 0), vec4(0, 0, 0, 1));
}

void fragment() {
	vec2 d = UV * 2.0 - 1.0;
	float r = length(d);
	float core = exp(-r * r * 18.0);
	float halo = exp(-r * r * 3.5) * 0.35;
	vec3 wp = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float f = mix(1.0, 0.35 + 0.65 * pow(0.5 + 0.5 * sin(TIME * 3.1 + dot(wp, vec3(12.9, 7.3, 4.1))), 3.0), flicker);
	ALBEDO = color * (core + halo) * intensity * f * smoothstep(1.0, 0.55, r);
}
