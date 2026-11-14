shader_type spatial;
// Loc Gio Dong Que (L): the translucent wind funnel round the child. A unit
// tube (UV.x = around 0..1, UV.y = height 0..1). The vertex stage shapes it
// into a funnel (narrow at the feet, wide above), grows it from the ground up
// while `build` rises, sways the axis and, after `burst` starts, blows it
// outward. The fragment draws spiralling wind streaks (periodic noise, so no
// seam), warmer dust near the ground and a soft fresnel rim. Several layers with
// different radii and spin share this shader.
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, fog_disabled;

#include "res://shaders/vfx_noise.gdshaderinc"

uniform float age = 0.0;
uniform float build = 1.0;      // 0..1 funnel growth
uniform float power = 1.0;      // 0..1 how strong the whirl has become (spin, opacity)
uniform float burst = -1.0;     // seconds since the hurl (-1: not yet)
uniform float r_base = 0.8;
uniform float r_top = 2.3;
uniform float height = 3.6;
uniform float spin = 5.0;
uniform float twist = 3.0;
uniform float seed = 0.0;
uniform float layer_alpha = 1.0;
uniform float line_amt = 1.0;   // crisp wind lines
uniform float soft_amt = 0.3;   // soft cloudy body
uniform float cloud_tint = 0.0; // 0 white wind .. 1 beige dust cloud
uniform vec3 light_col = vec3(1.0);
uniform vec3 dust_col : source_color = vec3(0.74, 0.62, 0.44);

varying float v_h;
varying float v_a;

void vertex() {
	float h = UV.y;
	float a = UV.x * 6.2831853;
	float vis = clamp(build * 1.35, 0.0, 1.0);
	float hh = h * vis;
	float bt = max(burst, 0.0);
	float r = mix(r_base, r_top, pow(hh, 1.25));
	r *= 0.55 + 0.45 * build;
	r *= 1.0 + 0.07 * sin(age * 5.0 + h * 9.0 + seed) + 0.05 * sin(a * 3.0 - age * 4.0 + h * 5.0 + seed * 2.0);
	vec2 sway = vec2(sin(age * 2.1 + seed + hh * 3.0), cos(age * 1.7 + seed * 1.3 + hh * 2.5)) * 0.2 * hh * build;
	float expand = step(0.0, burst) * (bt * 5.0 + bt * bt * 6.0);
	r += expand * (0.35 + hh);
	float y = hh * height * (1.0 + step(0.0, burst) * bt * 0.8);
	VERTEX = vec3(cos(a) * r + sway.x, y, sin(a) * r + sway.y);
	NORMAL = vec3(cos(a), 0.0, sin(a));
	v_h = h;
	v_a = a;
}

// thin crisp wind lines: contour lines of a noise that varies slowly along the spiral
float wind_line(vec3 q, float w) {
	float n = vfx_vnoise3(q);
	return 1.0 - smoothstep(0.0, w, abs(n - 0.5));
}

void fragment() {
	float h = v_h;
	float rot = v_a - age * spin * (1.25 - 0.6 * h) * (0.6 + 0.6 * power) - h * twist + seed;
	vec3 q = vec3(cos(rot) * 2.0, sin(rot) * 2.0, h * 2.6 - age * 0.7 + seed);
	float n = vfx_vnoise3(q) * 0.62 + vfx_vnoise3(q * 2.3 + 4.0) * 0.38;
	float soft = smoothstep(0.42, 0.78, n);
	// crisp streak lines, finer along the spiral
	float l1 = wind_line(vec3(cos(rot) * 3.2, sin(rot) * 3.2, h * 1.4 - age * 0.5 + seed * 1.7), 0.14);
	float l2 = wind_line(vec3(cos(rot * 1.5) * 4.5, sin(rot * 1.5) * 4.5, h * 2.2 - age * 0.9 + 9.0), 0.1);
	float rim = pow(1.0 - abs(dot(normalize(NORMAL), normalize(VIEW))), 1.6);
	float vert = smoothstep(0.0, 0.12, h) * (1.0 - smoothstep(0.72, 1.0, h));
	// see-through where we look straight through the wall, denser at the silhouette
	float vol = mix(0.12, 1.0, rim); // the near wall stays clear: the child is seen inside
	float big = smoothstep(0.34, 0.72, vfx_vnoise3(vec3(cos(rot) * 1.3, sin(rot) * 1.3, h * 1.6 - age * 0.45 + seed)) * 0.7 + n * 0.3);
	float pulse = 0.65 + 0.35 * sin(h * 10.0 - age * 6.0 + v_a * 2.0);
	float low_b = 1.0 - smoothstep(0.0, 0.35, h);
	float a = (0.03 + soft_amt * (0.5 * soft + 0.8 * big) * (1.0 + 0.3 * low_b) + line_amt * (0.95 * l1 + 0.7 * l2) * pulse) * vol * vert + rim * 0.12 * vert;
	float bt = max(burst, 0.0);
	float fade = clamp(build * 1.6, 0.0, 1.0) * (1.0 - step(0.0, burst) * smoothstep(0.0, 0.22, bt)); // gone before it swells over the camera
	a *= fade * layer_alpha * (0.55 + 0.45 * power);
	float low = 1.0 - smoothstep(0.0, 0.42, h);
	vec3 col = mix(vec3(0.95, 0.98, 1.0), vec3(0.84, 0.8, 0.72), cloud_tint);
	col = mix(col, dust_col, low * 0.9);
	col *= 0.9 + 0.2 * n;
	ALBEDO = col * light_col;
	ALPHA = clamp(a, 0.0, 0.8);
}
