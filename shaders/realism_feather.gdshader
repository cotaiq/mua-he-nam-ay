shader_type spatial;
render_mode cull_disabled, diffuse_burley;
// One feather card: UV.y from quill (0) to tip (1); tapered vane with a
// central rachis and barb striations, alpha-cut outline.

uniform vec3 color : source_color = vec3(0.94, 0.92, 0.86);
uniform vec3 tip_color : source_color = vec3(0.72, 0.7, 0.66);

void fragment() {
	float y = UV.y;
	float x = UV.x - 0.5;
	float w = 0.5 * pow(sin(clamp(y * 1.02, 0.0, 1.0) * 3.14159 * 0.5 + 0.3), 0.6) * (1.0 - smoothstep(0.82, 1.0, y) * 0.9);
	if (abs(x) > w) { discard; }
	float rachis = 1.0 - smoothstep(0.0, 0.02, abs(x));
	float barbs = 0.5 + 0.5 * sin((y * 70.0 + abs(x) * 30.0) * 3.14159);
	vec3 c = mix(color, tip_color, smoothstep(0.55, 1.0, y));
	c *= 0.86 + 0.14 * barbs;
	c = mix(c, c * 0.8, rachis);
	ALBEDO = c;
	ROUGHNESS = 0.8;
	BACKLIGHT = c * 0.55;
	if (!FRONT_FACING) { NORMAL = -NORMAL; }
}
