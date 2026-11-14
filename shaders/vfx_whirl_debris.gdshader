shader_type spatial;
// Loc Gio Dong Que: leaves, rice straw and dust puffs carried up the funnel.
// One MultiMesh instance each; INSTANCE_CUSTOM = (cycle phase, speed factor,
// shell factor, seed). The motion is analytic in the owner's local space (it
// follows the child with the node): each piece rides a helix up the funnel,
// loops back to the foot, and tumbles. After `burst` starts, every piece is
// frozen where it was and flung outwards on a ballistic arc.
// kind: 0 leaf, 1 straw, 2 dust puff (billboard).
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, fog_disabled;

#include "res://shaders/vfx_noise.gdshaderinc"

uniform float age = 0.0;
uniform float freeze_age = 0.0; // age at the hurl (pieces freeze their helix there)
uniform float build = 1.0;
uniform float power = 1.0;
uniform float burst = -1.0;
uniform float r_base = 0.8;
uniform float r_top = 2.3;
uniform float height = 3.6;
uniform float spin = 5.0;
uniform float kind = 0.0;
uniform float height_scale = 1.0;
uniform float piece_size = 1.0;
uniform vec3 light_col = vec3(1.0);

varying float v_alpha;
varying float v_seed;

vec3 rot_axis(vec3 v, vec3 axis, float ang) {
	float c = cos(ang);
	float s = sin(ang);
	return v * c + cross(axis, v) * s + axis * dot(axis, v) * (1.0 - c);
}

void vertex() {
	float seed = INSTANCE_CUSTOM.w;
	float t = (burst >= 0.0) ? freeze_age : age;
	float bt = max(burst, 0.0);
	float cyc = fract(INSTANCE_CUSTOM.x + t * (0.11 + 0.12 * INSTANCE_CUSTOM.y));
	float vis = clamp(build * 1.35, 0.0, 1.0);
	float hh = cyc * height_scale * vis;
	float r = mix(r_base, r_top, pow(hh, 1.25)) * (0.55 + 0.45 * build) * (0.62 + 0.95 * INSTANCE_CUSTOM.z);
	float ang = seed * 6.2831853 + t * spin * (1.2 - 0.6 * hh) * (0.7 + 0.5 * INSTANCE_CUSTOM.y);
	vec2 sway = vec2(sin(t * 2.1 + hh * 3.0), cos(t * 1.7 + hh * 2.5)) * 0.2 * hh * build;
	vec3 center = vec3(cos(ang) * r + sway.x, hh * height + 0.06 + 0.05 * sin(t * 7.0 + seed * 30.0), sin(ang) * r + sway.y);
	// the hurl: out and up, then falling
	vec3 outward = normalize(vec3(center.x, 0.0, center.z) + vec3(0.001));
	vec3 tang = vec3(-outward.z, 0.0, outward.x);
	float fly = 5.0 + 5.0 * INSTANCE_CUSTOM.y;
	center += step(0.0, burst) * (outward * fly * bt + tang * 2.5 * bt + vec3(0.0, 3.0 * bt - 5.5 * bt * bt, 0.0));
	center.y = max(center.y, 0.04);
	float cyc_fade = smoothstep(0.0, 0.1, cyc) * (1.0 - smoothstep(0.82, 1.0, cyc));
	float shown = step(INSTANCE_CUSTOM.z * 0.0 + fract(seed * 7.13), 0.3 + 0.7 * power);
	float after = 1.0 - step(0.0, burst) * smoothstep(0.35, 1.0, bt);
	v_alpha = cyc_fade * shown * after * clamp(build * 2.0, 0.0, 1.0);
	v_seed = seed;

	float sz = piece_size * (0.8 + 0.5 * fract(seed * 3.7));
	if (kind > 1.5) {
		// dust puff: a camera-facing soft quad that swells as it rises
		sz *= (0.7 + 1.4 * hh);
		vec3 cw = (MODEL_MATRIX * vec4(center, 1.0)).xyz;
		MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], vec4(cw, 1.0));
		VERTEX = vec3(VERTEX.xy * sz, 0.0);
	} else {
		vec3 axis = normalize(vec3(vfx_hash11(seed + 1.0) - 0.5, vfx_hash11(seed + 2.0) - 0.2, vfx_hash11(seed + 3.0) - 0.5));
		float tumble = (burst >= 0.0 ? t + bt * 1.4 : t) * (3.0 + 5.0 * vfx_hash11(seed + 4.0)) + seed * 20.0;
		vec3 local = vec3(VERTEX.x, VERTEX.y, 0.0);
		if (kind < 0.5) {
			local *= vec3(0.14, 0.24, 1.0) * sz;
		} else {
			local *= vec3(0.30, 0.022, 1.0) * sz;
		}
		VERTEX = center + rot_axis(local, axis, tumble);
	}
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	vec3 col;
	float a;
	float hs = fract(v_seed * 5.31);
	if (kind < 0.5) {
		float w = pow(max(1.0 - abs(p.y), 0.0), 0.65) * 0.92;
		a = smoothstep(w, w - 0.14, abs(p.x));
		float vein = smoothstep(0.1, 0.0, abs(p.x)) * 0.25;
		vec3 g1 = vec3(0.32, 0.60, 0.17);
		vec3 g2 = vec3(0.55, 0.74, 0.22);
		vec3 g3 = vec3(0.82, 0.70, 0.24);
		vec3 g4 = vec3(0.58, 0.40, 0.18);
		col = hs < 0.4 ? mix(g1, g2, hs / 0.4) : (hs < 0.75 ? mix(g2, g3, (hs - 0.4) / 0.35) : mix(g3, g4, (hs - 0.75) / 0.25));
		col = col * (0.82 + 0.3 * sin(age * 6.0 + v_seed * 17.0)) + vein;
	} else if (kind < 1.5) {
		a = smoothstep(1.0, 0.6, abs(p.x)) * smoothstep(1.0, 0.0, abs(p.y));
		col = mix(vec3(0.92, 0.78, 0.38), vec3(0.8, 0.64, 0.28), hs) * (0.85 + 0.25 * sin(age * 9.0 + v_seed * 11.0));
	} else {
		float n = vfx_vnoise(UV * 4.0 + vec2(v_seed * 3.0, age * 0.7));
		a = smoothstep(1.0, 0.1, length(p)) * (0.5 + 0.6 * n) * 0.34;
		col = mix(vec3(0.74, 0.62, 0.45), vec3(0.88, 0.84, 0.76), n * 0.6);
	}
	ALBEDO = col * light_col;
	ALPHA = clamp(a * v_alpha, 0.0, 1.0);
}
