shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;
// Task 3 (wave 4 summit flags): a small cloth-like wave on a red flag, with a
// crisp yellow five-point star near its centre — no texture needed, so no
// new art asset. UV.x runs 0 (hoist, at the pole) -> 1 (the free edge); the
// wave amplitude grows with UV.x so the hoist stays pinned to the pole.
// The star is Inigo Quilez's sdStar5 SDF (antialiased with fwidth, not a
// stepped radius wobble), which is what actually gives it sharp points
// instead of a rounded, flower-like blob.

uniform float wind : hint_range(0.0, 2.0) = 1.0;

// The flag mesh is 0.9 m wide by 0.56 m tall (Summits.gd's _make_flag_mesh);
// a shape drawn in plain UV space would render as an ellipse stretched by
// that ratio, so every shape/derivative below is done in this "physical"
// units-of-metres space instead of raw UV.
const float FLAG_W = 0.9;
const float FLAG_H = 0.56;

varying vec3 v_normal;

// Same z/y displacement used for VERTEX below, factored out so the vertex
// shader can also differentiate it (finite differences) to build a real,
// animated fold normal instead of the flat rest-pose one.
float wave_z(float u, float v, float t) {
	float reach = u; // 0 at the pole, 1 at the free edge
	float wave = sin(t * 3.2 + u * 7.0) * 0.10 * reach;
	float ripple = sin(t * 6.1 + u * 13.0 + v * 4.0) * 0.035 * reach;
	return wave + ripple;
}

float wave_y(float u, float t) {
	float reach = u;
	return sin(t * 2.0 + u * 4.0) * 0.03 * reach;
}

void vertex() {
	float u = UV.x;
	float v = UV.y;
	VERTEX.z += wave_z(u, v, TIME) * wind;
	VERTEX.y += wave_y(u, TIME) * wind;

	// Finite-difference tangents in real metres, from the same displacement
	// functions, so the surface normal actually follows the cloth's ripple
	// (the rest-pose normal from generate_normals() never moves otherwise,
	// which is why the flag used to look flat and washed out).
	const float eps = 0.02;
	float dz_du = (wave_z(u + eps, v, TIME) - wave_z(u - eps, v, TIME)) / (2.0 * eps);
	float dz_dv = (wave_z(u, v + eps, TIME) - wave_z(u, v - eps, TIME)) / (2.0 * eps);
	float dy_du = (wave_y(u + eps, TIME) - wave_y(u - eps, TIME)) / (2.0 * eps);
	vec3 tangent_u = vec3(FLAG_W, dy_du * wind, dz_du * wind);
	vec3 tangent_v = vec3(0.0, -FLAG_H, dz_dv * wind);
	v_normal = normalize(cross(tangent_u, tangent_v));
	NORMAL = v_normal;
}

// IQ's 5-point star SDF (https://iquilezles.org/articles/distfunctions2d/):
// r is the outer radius, rf the inner/outer ratio (smaller = sharper spikes).
float sd_star5(vec2 p, float r, float rf) {
	const vec2 k1 = vec2(0.809016994375, -0.587785252292);
	const vec2 k2 = vec2(-0.809016994375, -0.587785252292);
	p.x = abs(p.x);
	p -= 2.0 * max(dot(k1, p), 0.0) * k1;
	p -= 2.0 * max(dot(k2, p), 0.0) * k2;
	p.x = abs(p.x);
	p.y -= r;
	vec2 ba = rf * vec2(-k1.y, k1.x) - vec2(0.0, 1.0);
	float h = clamp(dot(p, ba) / dot(ba, ba), 0.0, r);
	return length(p - ba * h) * sign(p.y * ba.x - p.x * ba.y);
}

void fragment() {
	vec2 c = (UV - vec2(0.46, 0.5)) * vec2(FLAG_W, FLAG_H);
	float d = sd_star5(c, 0.155, 0.45);
	float aa = max(fwidth(d), 0.0008);
	float star = 1.0 - smoothstep(-aa, aa, d);

	// #DA251D / #FFFF00, pulled down a stop: this scene's bright hazy-sky
	// ambient plus filmic tonemapping (Realism.gd's env.tonemap_white/
	// exposure) compresses bright, near-1.0 albedo straight toward pastel —
	// a strong (or emissive-boosted) full-brightness red/yellow tonemaps to
	// a washed coral/cream, not a deep saturated colour. A darker, still
	// fully-saturated (zero blue-green muddiness) base survives that
	// highlight compression instead.
	vec3 red = vec3(0.62, 0.045, 0.035);
	vec3 yellow = vec3(0.92, 0.78, 0.02);
	vec3 col = mix(red, yellow, star);

	// Subtle cloth fold darkening: NORMAL tilts away from straight-out-of-
	// the-flag (v_normal.z ~ 1) in every ripple trough/crest, so use that
	// tilt as a cheap extra AO term on top of the real diffuse lighting.
	float fold = clamp(1.0 - abs(v_normal.z), 0.0, 1.0);
	col *= mix(1.0, 0.7, fold);

	ALBEDO = col;
	EMISSION = col * 0.12; // just enough to keep the dye from ever looking flat-lit
	if (!FRONT_FACING) { NORMAL = -NORMAL; }
	// Low specular/high roughness: at this glancing, hazy sky angle a
	// normal cloth specular value bounces enough white sky light back to
	// wash the dye out further.
	ROUGHNESS = 0.95;
	METALLIC = 0.0;
	SPECULAR = 0.03;
}
