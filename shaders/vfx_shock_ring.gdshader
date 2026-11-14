shader_type spatial;
// Ground shockwave: a bright crisp front that runs out to the plane's edge, a faint
// spoked wake behind it (never a filled disc), fading as it goes. The plane is 2x2
// scaled to the ring radius, so r = 1 at the edge.
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled;
uniform vec4 tint : source_color = vec4(1.0, 0.8, 0.3, 1.0);
uniform float t = 0.0;
uniform float spokes = 22.0;
uniform float strength = 1.0;
void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float ang = atan(p.y, p.x);
	float e = 1.0 - pow(1.0 - clamp(t, 0.0, 1.0), 2.6);
	float front = 0.08 + e * 0.88;
	float w = 0.03 + 0.05 * (1.0 - t);
	float edge = exp(-pow((r - front) / w, 2.0));
	float wake = smoothstep(front - 0.5 * (0.4 + e), front - 0.02, r) * step(r, front);
	float sp = 0.5 + 0.5 * sin(ang * spokes + sin(ang * 5.0) * 1.5);
	sp = pow(sp, 2.0);
	float fade = pow(1.0 - t, 1.4) * (1.0 - smoothstep(0.9, 1.0, r));
	float a = (edge * 1.15 + wake * (0.03 + 0.14 * sp)) * fade * strength;
	vec3 c = mix(tint.rgb, vec3(1.0, 0.95, 0.75), edge * edge * 0.75);
	ALBEDO = c;
	ALPHA = clamp(a, 0.0, 1.0);
}
