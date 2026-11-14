shader_type spatial;
render_mode cull_disabled, diffuse_burley;
// Butterfly wing on a quad (UV.x 0 at the body): forewing and hindwing
// lobes, dark veins and border, pale spots, scale sheen.

uniform vec3 color : source_color = vec3(0.95, 0.8, 0.35);

void fragment() {
	vec2 p = vec2(UV.x, UV.y - 0.5);
	// forewing: ellipse up and out; hindwing: smaller, down
	float fore = length((p - vec2(0.5, 0.18)) / vec2(0.52, 0.34));
	float hind = length((p - vec2(0.38, -0.2)) / vec2(0.38, 0.28));
	float wing = min(fore, hind);
	if (wing > 1.0 || UV.x < 0.02) { discard; }
	float border = smoothstep(0.78, 0.95, wing);
	float vein = smoothstep(0.93, 1.0, sin(atan(p.y, p.x) * 18.0)) * 0.6;
	float spots = smoothstep(0.1, 0.06, length(p - vec2(0.78, 0.22))) + smoothstep(0.07, 0.04, length(p - vec2(0.62, 0.34)));
	vec3 c = color;
	c = mix(c, vec3(0.05, 0.04, 0.035), max(border, vein * (1.0 - border)));
	c = mix(c, vec3(0.95, 0.94, 0.9), spots * border);
	ALBEDO = c;
	ROUGHNESS = 0.45;
	SPECULAR = 0.6;
	BACKLIGHT = c * 0.5;
	if (!FRONT_FACING) { NORMAL = -NORMAL; }
}
