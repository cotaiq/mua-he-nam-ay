shader_type spatial;
// Foam ring and ripples that spread from where a water jet hits the ground or a
// pond. A horizontal quad (UV 0..1); `t` runs 0..1 over the effect's life.
// A bright lacy foam front races outwards, a second softer ripple trails it,
// and a splash of foam sits in the middle for the first moments.
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;

#include "res://shaders/vfx_noise.gdshaderinc"

uniform float t = 0.0;
uniform float power = 1.0;
uniform vec3 light_col = vec3(1.0);
uniform vec3 foam_col : source_color = vec3(0.92, 0.97, 1.0);

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float ang = atan(p.y, p.x);
	float e = 1.0 - pow(1.0 - clamp(t, 0.0, 1.0), 2.2);
	float front = 0.18 + 0.82 * e;
	float lace = vfx_vnoise(vec2(ang * 3.0, r * 9.0 - t * 3.0) + 2.0);
	float lace2 = vfx_vnoise(vec2(ang * 7.0 + 3.0, r * 15.0));
	float band = smoothstep(0.24, 0.0, abs(r - front)) * (0.35 + 0.9 * lace) * (0.6 + 0.6 * lace2);
	float front2 = 0.1 + 0.7 * e;
	float band2 = smoothstep(0.1, 0.0, abs(r - front2 * 0.82)) * 0.45 * (0.4 + lace2);
	float core = smoothstep(0.55, 0.0, r) * (1.0 - smoothstep(0.0, 0.45, t)) * (0.5 + 0.7 * lace);
	float a = (band + band2 + core) * (1.0 - smoothstep(0.35, 1.0, t)) * smoothstep(1.0, 0.85, r);
	ALBEDO = foam_col * light_col;
	ALPHA = clamp(a * 1.15 * power, 0.0, 0.95);
}
