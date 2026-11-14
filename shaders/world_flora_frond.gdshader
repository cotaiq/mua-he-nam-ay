// Outer World flora (fix round 1): procedural leaf shapes drawn on cheap
// strip/card geometry for the species the leaf atlas can't do.
// Vertex data (FloraMeshes._strip):
//   UV    x: across (0 = rachis / midrib / strand start, 1 = edge), y: along (0 = base, 1 = tip)
//   UV2.x mode + dryness * 0.999  (mode 0 palm pinnate, 1 casuarina needles, 2 banana blade, 3 bang leaf rosette)
//   UV2.y integer parameter + per-leaf seed in the fraction
//          (0: leaflets per side, 1: strands across, 2: tear amount * 100, 3: red-leaf percent)
//   COLOR rgb: base colour (sRGB), a: sway weight (0 attached .. 1 free tip)
// Shading: two-sided, normal bent toward the sky so leaves never go black in
// daylight, plus translucency (BACKLIGHT) for leaves seen against the sun.
shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx, depth_draw_opaque;

uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform float wind = 1.0;
uniform float alpha_cut = 0.5;

#include "res://shaders/cam_fade.gdshaderinc"

varying vec3 v_world;
varying float v_tint;
varying float v_sway;

float h11(float n) {
	return fract(sin(n * 127.1 + 311.7) * 43758.5453);
}

vec3 lin(vec3 c) {
	return pow(max(c, vec3(0.0)), vec3(2.2));
}

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float gust = texture(noise_tex, wp.xz * 0.01 + TIME * vec2(0.015, 0.01)).r;
	float w = COLOR.a;
	vec3 off = vec3(
		sin(TIME * 1.1 + wp.x * 0.15 + wp.z * 0.1),
		sin(TIME * 2.3 + wp.x * 0.7 + wp.y) * 0.5,
		cos(TIME * 0.9 + wp.z * 0.13)) * (0.3 + gust) * 0.09 * w * w * wind;
	VERTEX += inverse(mat3(MODEL_MATRIX)) * off;
	v_world = wp + off;
	v_tint = INSTANCE_CUSTOM.r;
	v_sway = w;
}

void fragment() {
	if (cam_fade_discard(v_world, CAMERA_POSITION_WORLD, FRAGCOORD.xy)) {
		discard;
	}
	int mode = int(floor(UV2.x + 0.0005));
	float dry = clamp(fract(UV2.x + 0.0005) * 1.001, 0.0, 1.0);
	float prm = floor(UV2.y + 0.0005);
	float seed = fract(UV2.y + 0.0005);
	float x = UV.x;
	float y = UV.y;
	vec3 base = lin(COLOR.rgb);
	vec3 col = base;
	float alpha = 1.0;
	float spec = 0.3;

	if (mode == 0) {
		// ---- palm frond half: slanted leaflets off a rachis
		vec3 rachis_col = mix(base, lin(vec3(0.62, 0.6, 0.36)), 0.55);
		if (y < 0.09) {
			alpha = 1.0;
			col = rachis_col;
		} else {
			float n = max(prm, 8.0);
			float s = y * n - x * n * 0.11;
			float id = floor(s);
			float f = fract(s);
			float r1 = h11(id + seed * 91.0);
			float r2 = h11(id * 1.73 + seed * 17.0);
			float len = (0.8 + 0.2 * r1) * (1.0 - dry * 0.4 * r2);
			float u = x / len;
			float wl = 0.36 * (1.0 - smoothstep(0.6, 1.0, u)) * (0.55 + 0.45 * smoothstep(0.0, 0.18, x));
			wl = max(wl, fwidth(s) * 0.75);
			float inside = step(abs(f - 0.5), wl) * step(u, 1.0);
			if (r2 < 0.03 + dry * 0.25) {
				inside = 0.0; // missing / broken leaflet
			}
			float rach = step(x, 0.035);
			alpha = max(inside, rach);
			float fold = 1.0 - abs(f - 0.5) / max(wl, 1e-3); // 1 on the leaflet midvein
			col = base * mix(0.82, 1.12, r1) * (0.9 + 0.12 * fold);
			col = mix(col, lin(vec3(0.66, 0.6, 0.3)), smoothstep(0.75, 1.0, u) * 0.35);
			col = mix(col, rachis_col, rach * (1.0 - inside * 0.3));
			spec = 0.45;
		}
		col = mix(col, lin(vec3(0.5, 0.36, 0.2)) * mix(0.8, 1.15, h11(floor(y * 40.0) + seed * 5.0)), dry);
	} else if (mode == 1) {
		// ---- casuarina: fine drooping jointed needle strands
		float sn = max(prm, 6.0);
		float xs = x * sn;
		float id = floor(xs);
		float r1 = h11(id + seed * 57.0);
		float r2 = h11(id * 3.1 + seed * 13.0);
		float f = fract(xs + sin(y * 4.0 + r1 * 6.28) * 0.25 * y);
		float len = (0.5 + 0.5 * r2) * (1.0 - pow(abs(x * 2.0 - 1.0), 2.0) * 0.5);
		float wl = max(0.12, fwidth(xs) * 0.6);
		float start = r1 * 0.12;
		alpha = step(abs(f - 0.5), wl) * step(y, len) * step(start, y);
		if (y < 0.035 && abs(x - 0.5) < 0.45) {
			alpha = 1.0; // the twig
			col = lin(vec3(0.4, 0.33, 0.24));
		} else {
			col = base * (0.8 + 0.35 * r2) * (1.0 - 0.18 * step(0.82, fract(y * 34.0 + r1)));
		}
		col = mix(col, lin(vec3(0.52, 0.42, 0.28)), dry);
	} else if (mode == 2) {
		// ---- banana blade half: pale midrib, parallel veins, tears along the veins
		float tear = prm / 100.0;
		float en = texture(noise_tex, vec2(y * 2.3, seed * 3.0)).r;
		if (x > 0.985 - en * 0.05) {
			alpha = 0.0;
		}
		float tn = 26.0;
		float s = y * tn - x * tn * 0.05;
		float id = floor(s);
		float f = fract(s);
		float r = h11(id + seed * 37.0);
		float depth = mix(0.2, 0.93, h11(id * 2.3 + seed * 11.0));
		float torn = 0.0;
		if (r < tear && x > 1.0 - depth && y > 0.06) {
			float gap = 0.03 + 0.22 * (x - (1.0 - depth)) / depth;
			gap = max(gap, fwidth(s) * 0.5);
			if (abs(f - 0.5) < gap) {
				alpha = 0.0;
			}
			torn = smoothstep(gap + 0.12, gap, abs(f - 0.5));
		}
		float mid = 1.0 - smoothstep(0.035, 0.07, x);
		float vein = 1.0 - smoothstep(0.0, 0.08, abs(fract(s * 3.0) - 0.5));
		col = base * (0.93 + 0.1 * vein) * mix(0.9, 1.06, en);
		col = mix(col, lin(vec3(0.72, 0.76, 0.46)), mid);
		// dry, browned margins and tear edges on older leaves
		float margin = smoothstep(0.88, 1.0, x) + torn * 0.6;
		col = mix(col, lin(vec3(0.5, 0.42, 0.22)), clamp(margin * (0.25 + tear), 0.0, 1.0) * 0.8);
		col = mix(col, lin(vec3(0.66, 0.54, 0.34)) * mix(0.8, 1.1, vein + en * 0.5), dry);
		spec = 0.4;
	} else {
		// ---- bang whorl: 6-8 big obovate leaves radiating from the card centre
		vec2 p = UV * 2.0 - 1.0;
		float r = length(p);
		float th = atan(p.y, p.x);
		float n = 6.0 + floor(h11(seed * 19.0) * 3.0);
		float a = th / 6.2831853 * n + seed * 7.0;
		float id = floor(a + 0.5);
		float da = (a - id) * 6.2831853 / n;
		float along = r * cos(da);
		float across = abs(r * sin(da));
		float L = 0.8 + 0.2 * h11(id + seed * 23.0);
		float u = along / L;
		float wid = 0.36 * L * pow(clamp(u, 0.0, 1.0), 0.8) * sqrt(max(1.0 - pow(clamp(u, 0.0, 1.0), 5.0), 0.0));
		alpha = step(across, wid) * step(0.05, along) * step(u, 1.0);
		float stalk = step(across, 0.018) * step(along, 0.2);
		alpha = max(alpha, stalk);
		float rl = h11(id * 5.3 + seed * 29.0);
		vec3 leaf = base * mix(0.85, 1.12, h11(id * 2.1 + seed));
		if (rl < prm / 100.0) {
			leaf = mix(lin(vec3(0.72, 0.2, 0.08)), lin(vec3(0.85, 0.5, 0.12)), h11(id * 7.7 + seed));
		}
		float midv = 1.0 - smoothstep(0.0, 0.02, across);
		col = leaf * (0.78 + 0.25 * u);
		col = mix(col, lin(vec3(0.7, 0.72, 0.45)), midv * 0.5);
		spec = 0.45;
	}

	ALPHA = alpha;
	ALPHA_SCISSOR_THRESHOLD = alpha_cut;
	col *= mix(0.9, 1.1, v_tint);
	ALBEDO = col;
	ROUGHNESS = 0.55;
	SPECULAR = spec;
	AO = mix(0.6, 1.0, v_sway);
	AO_LIGHT_AFFECT = 0.3;
	BACKLIGHT = col * 0.65;
	// bend toward the sky: thin leaves lit from above never render black
	vec3 upv = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	NORMAL = normalize(mix(NORMAL, upv, 0.45));
}
