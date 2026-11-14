shader_type spatial;
// Soft additive glow sprite for the firefly swarm (game/vfx/FireflySwarm.gd).
// One quad per instance, always facing the camera; the instance colour carries
// the warm tint and its alpha the blink. A small bright core inside a wide halo.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled;

uniform float intensity = 1.7;

void vertex() {
	// billboard that keeps the instance's scale (MultiMesh friendly)
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(
		vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0),
		vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0),
		vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0),
		vec4(0.0, 0.0, 0.0, 1.0));
}

void fragment() {
	vec2 q = UV * 2.0 - 1.0;
	float d2 = dot(q, q);
	float halo = exp(-d2 * 5.5);
	float core = exp(-d2 * 40.0);
	float edge = smoothstep(1.0, 0.75, sqrt(d2));
	ALBEDO = COLOR.rgb * (halo * 0.5 + core * 1.5) * intensity;
	ALPHA = COLOR.a * edge;
}
