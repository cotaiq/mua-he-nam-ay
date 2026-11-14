shader_type spatial;
// Ribbon for the star-leap trail and the falling-star streak. Vertex colour: rgb = tint,
// a = fade along the ribbon. UV.y runs across (0..1), UV.x along (0 at the head).
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled;
uniform float glow = 1.0;
void fragment() {
	float across = abs(UV.y * 2.0 - 1.0);
	float core = exp(-across * across * 14.0);
	float body = 1.0 - smoothstep(0.62, 1.0, across);
	float flick = 0.88 + 0.12 * sin(UV.x * 70.0 - TIME * 30.0);
	// saturated gold with an amber rim so it reads on pale sand as well as on green
	vec3 rim = vec3(1.0, 0.5, 0.1);
	vec3 col = mix(rim, COLOR.rgb, smoothstep(0.95, 0.5, across));
	col = mix(col, vec3(1.0, 0.97, 0.82), core * core * 0.9);
	ALBEDO = col * glow;
	ALPHA = clamp(COLOR.a * (body * 0.88 + core * 0.3) * flick, 0.0, 1.0);
}
