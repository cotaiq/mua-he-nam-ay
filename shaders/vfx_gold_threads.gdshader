shader_type spatial;
// Fine gold threads (Bước Nhảy Sao's trail, the fireflies' flight lines): thin
// camera-facing quads, additive, a hot hair-thin core inside a soft glow.
// Vertex colour: rgb = tint, a = strength. UV.y runs across (0..1), UV.x along.
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
uniform float glow = 1.0;
void fragment() {
	float across = abs(UV.y * 2.0 - 1.0);
	float core = exp(-across * across * 30.0);
	float soft = exp(-across * across * 4.0) * 0.35;
	float twinkle = 0.8 + 0.2 * sin(UV.x * 140.0 - TIME * 24.0);
	vec3 col = mix(COLOR.rgb, vec3(1.0, 0.96, 0.8), core * 0.7);
	ALBEDO = col * (core + soft) * COLOR.a * twinkle * glow;
	ALPHA = 1.0;
}
