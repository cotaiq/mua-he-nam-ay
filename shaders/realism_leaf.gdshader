shader_type spatial;
render_mode cull_disabled, diffuse_burley;
// Single falling leaf on a quad: pointed blade with midrib and veins.

uniform vec3 color : source_color = vec3(0.4, 0.5, 0.2);
uniform float dry = 0.0;

#include "res://shaders/cam_fade.gdshaderinc"

varying vec3 v_world;

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	if (cam_fade_discard(v_world, CAMERA_POSITION_WORLD, FRAGCOORD.xy)) {
		discard;
	}
	vec2 p = UV - vec2(0.5, 0.0);
	float y = UV.y;
	float half_w = 0.46 * pow(sin(clamp(y, 0.0, 1.0) * 3.14159), 0.85) * (1.0 - 0.25 * y);
	float edge = half_w - abs(p.x);
	float rib = 1.0 - smoothstep(0.0, 0.012, abs(p.x));
	float veins = smoothstep(0.93, 1.0, sin((y * 10.0 - abs(p.x) * 8.0) * 3.14159)) * step(0.02, abs(p.x));
	vec3 c = color * (0.85 + 0.25 * y);
	c = mix(c, c * vec3(1.35, 1.2, 0.7), dry * (0.5 + 0.5 * abs(p.x) / max(half_w, 0.01)));
	c = mix(c, c * 1.25, rib * 0.6 + veins * 0.25);
	ALBEDO = c;
	ALPHA = step(0.0, edge);
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	ROUGHNESS = 0.55;
	SPECULAR = 0.4;
	BACKLIGHT = c * 0.7;
	if (!FRONT_FACING) { NORMAL = -NORMAL; }
}
