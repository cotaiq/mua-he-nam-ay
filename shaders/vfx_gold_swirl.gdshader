shader_type spatial;
// Bước Nhảy Sao's landing on the ground: a golden pool that swirls out from the
// touch-down point, with ripples running out through it one after another and
// a wavy, flame-like fringe, fading as `t` goes 0..1. A 2x2 plane scaled to the
// radius (r = 1 at its edge).
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
uniform float t = 0.0;
uniform float strength = 1.0;
uniform vec3 gold : source_color = vec3(1.0, 0.72, 0.25);
uniform vec3 hot : source_color = vec3(1.0, 0.93, 0.7);

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float ang = atan(p.y, p.x);
	float e = 1.0 - pow(1.0 - clamp(t, 0.0, 1.0), 2.2);
	float reach = 0.25 + 0.75 * e;
	// the pool: a swirl that winds out, brightest near the centre
	float swirl = 0.5 + 0.5 * sin(ang * 3.0 + r * 11.0 - t * 9.0 + vnoise(p * 4.0 + t * 2.0) * 3.0);
	float pool = smoothstep(reach, reach * 0.35, r) * (0.25 + 0.75 * swirl);
	// ripples: several fine rings travelling outward
	float rip = 0.0;
	for (int i = 0; i < 5; i++) {
		float fi = float(i);
		float front = fract(e * 0.9 + fi * 0.2) * reach;
		float w = 0.012 + 0.01 * fi;
		rip += exp(-pow((r - front) / w, 2.0)) * (1.0 - fi * 0.15);
	}
	rip *= smoothstep(reach + 0.02, reach * 0.6, r);
	// wavy fringe at the edge of the pool
	float wave = reach * (0.92 + 0.08 * sin(ang * 9.0 + t * 7.0) + 0.05 * vnoise(vec2(ang * 3.0, t * 4.0)));
	float fringe = exp(-pow((r - wave) / 0.035, 2.0)) * (0.6 + 0.4 * vnoise(vec2(ang * 6.0, t * 3.0)));
	float fade = pow(1.0 - clamp(t, 0.0, 1.0), 1.3) * (1.0 - smoothstep(0.92, 1.0, r));
	float a = (pool * 0.55 + rip * 0.9 + fringe * 0.8) * fade * strength;
	vec3 c = mix(gold, hot, clamp(rip * 0.8 + pool * 0.3, 0.0, 1.0));
	ALBEDO = c * a;
	ALPHA = 1.0;
}
