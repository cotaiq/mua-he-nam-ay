shader_type spatial;
// Triệu Hồi Đom Đóm: soft concentric gold rings on the ground under the child
// while the swarm is out. Thin bright lines with a faint haze between them,
// drifting slowly outward and breathing. A 2x2 plane scaled to the radius.
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
uniform float alpha = 1.0;
uniform vec3 gold : source_color = vec3(1.0, 0.78, 0.32);

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float lines = 0.0;
	for (int i = 0; i < 4; i++) {
		float fi = float(i);
		float rad = fract(0.18 + fi * 0.25 + TIME * 0.06) * 0.95;
		float w = 0.008 + 0.004 * fi;
		float life = sin(3.14159 * rad / 0.95);
		lines += exp(-pow((r - rad) / w, 2.0)) * life;
	}
	float haze = exp(-r * r * 3.5) * 0.12 * (0.85 + 0.15 * sin(TIME * 2.0));
	float edge = 1.0 - smoothstep(0.85, 1.0, r);
	vec3 c = mix(gold, vec3(1.0, 0.95, 0.8), clamp(lines * 0.5, 0.0, 1.0));
	ALBEDO = c * (lines * 0.9 + haze) * edge * alpha;
	ALPHA = 1.0;
}
