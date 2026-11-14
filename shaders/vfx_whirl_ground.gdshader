shader_type spatial;
// Loc Gio Dong Que: the swirl of dust the whirlwind drags over the ground round
// the child, and the shock ring of the hurl. A horizontal quad (UV 0..1) that
// covers the gameplay radius. Dust streaks spiral inwards and spin; `build`
// widens them, `burst` throws a ring outwards and fades everything.
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, fog_disabled;

#include "res://shaders/vfx_noise.gdshaderinc"

uniform float age = 0.0;
uniform float build = 1.0;
uniform float power = 1.0;
uniform float burst = -1.0;
uniform float spin = 5.0;
uniform vec3 light_col = vec3(1.0);
uniform vec3 dust_col : source_color = vec3(0.72, 0.6, 0.42);

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float ang = atan(p.y, p.x);
	float bt = max(burst, 0.0);
	float sw = ang + r * 3.2 - age * spin * 0.55 * (0.6 + 0.6 * power);
	vec3 q = vec3(cos(sw) * 1.8, sin(sw) * 1.8, r * 3.5 - age * 0.6);
	float n = vfx_vnoise3(q) * 0.6 + vfx_vnoise3(q * 2.4 + 3.0) * 0.4;
	float streak = smoothstep(0.42, 0.74, n);
	float reach = 0.28 + 0.62 * clamp(build * 1.3, 0.0, 1.0);
	float body = smoothstep(reach, reach * 0.55, r) * smoothstep(0.04, 0.2, r);
	float a = body * (0.14 + 0.5 * streak) * (0.5 + 0.5 * power);
	a *= 1.0 - step(0.0, burst) * smoothstep(0.0, 0.6, bt);
	// the hurl: a ring of dust and a puff in the middle
	float shock = 0.15 + 0.85 * (1.0 - pow(1.0 - clamp(bt / 0.7, 0.0, 1.0), 2.0));
	float ring = smoothstep(0.2, 0.0, abs(r - shock)) * (0.4 + 0.8 * n) * (1.0 - smoothstep(0.1, 0.8, bt));
	a += step(0.0, burst) * ring * 0.8;
	a *= smoothstep(1.0, 0.9, r);
	vec3 col = mix(dust_col, vec3(0.93, 0.9, 0.84), streak * 0.5);
	ALBEDO = col * light_col;
	ALPHA = clamp(a, 0.0, 0.75);
}
