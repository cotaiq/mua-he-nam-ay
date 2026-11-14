shader_type spatial;
render_mode cull_disabled, world_vertex_coords, diffuse_burley, specular_schlick_ggx;
// The national flag as real cloth (village flagpole, summit flags).
//
// The mesh is a flat grid, UV.x from the hoist (0, on the pole) to the fly
// (1), UV.y from the top edge (0) to the bottom (1); size = its metres. Here
// the grid is bent in "flag space" and put into the world:
//   * flag space: x runs downwind along the span, y up, z across the wind;
//   * the world wind (global wind_state: xz direction, strength 0..1) turns
//     the flag round its pole to stream downwind;
//   * strength decides everything else. In a dead calm the cloth hangs down
//     the pole; with a breeze it lifts, the fly rising towards horizontal,
//     and a wave train runs from the hoist to the fly (the wave lengthens
//     and the amplitude grows with the wind), with a quicker flutter at the
//     free end and the odd diagonal fold.
// The normal is taken from the displaced surface itself, so the folds shade
// (and the back is lit as the back). The surface is smooth cotton-satin:
// low roughness with a soft sheen at grazing angles (RIM), a fine weave in
// the normal, a sewn hem on all four edges, and the dye a touch deeper in
// the folds. The star is a five-point SDF, antialiased, centred on the
// cloth: its points-circle diameter is 3/5 of the flag's height.

global uniform vec3 wind_state;

uniform vec2 size = vec2(0.9, 0.6);
uniform vec3 red : source_color = vec3(0.72, 0.055, 0.04);
uniform vec3 yellow : source_color = vec3(0.98, 0.83, 0.03);
uniform float wave_gain = 1.0;

varying float v_fold;
varying float v_wave;

// Position in flag space of the cloth point (u, v), u along the span 0..1,
// v down the flag 0..1, w = the wind 0..1.
vec3 flag_space(float u, float v, float w, float t) {
	float W = size.x;
	float H = size.y;
	// the cloth's centreline first: it leaves the pole horizontally and, the
	// less wind, the more it hangs (a few steps of the angle integrated)
	float droop = pow(1.0 - w, 1.7) * 1.45;
	float x = 0.0;
	float y = 0.0;
	const int STEPS = 6;
	float ds = u / float(STEPS);
	for (int i = 0; i < STEPS; i++) {
		float sm = (float(i) + 0.5) / float(STEPS) * u;
		float phi = droop * pow(sm, 1.15);
		x += cos(phi) * ds * W;
		y -= sin(phi) * ds * W;
	}
	// the wave train
	float lam = mix(0.42, 0.78, w) * W; // wavelength grows with the wind
	float k = 6.2831853 / lam;
	float speed = mix(0.9, 4.2, w);
	float pin = smoothstep(0.0, 0.16, u); // the hoist stays on the pole
	float amp = (0.015 + 0.13 * w) * W * pin * wave_gain;
	float ph = k * u * W - t * speed * 2.0;
	float z = amp * (sin(ph + v * 1.6) + 0.35 * sin(2.1 * ph + v * 3.4 + 1.3));
	// quicker flutter at the fly
	float fly = smoothstep(0.55, 1.0, u);
	z += 0.04 * W * w * fly * sin(t * (9.0 + 8.0 * w) + u * 21.0 + v * 7.0);
	// the fly's edge whips a little as gusts pass
	z += 0.03 * W * w * fly * sin(t * 2.3 + 1.7) * (v - 0.5);
	// the cloth dips where a wave passes (length is conserved, roughly)
	y -= amp * amp / max(W, 0.1) * 6.0 * pin * (0.6 + 0.4 * sin(2.0 * ph));
	// a slight lift of the free corner in strong wind
	y += 0.05 * W * w * w * fly * sin(t * 1.7 + v * 2.0);
	// down the flag
	y -= v * H;
	// the top and bottom edges pull in a little where the cloth waves
	x -= abs(z) * 0.35 * (0.3 + v);
	return vec3(x, y, z);
}

vec3 to_world(vec3 f, vec3 origin, vec3 fx, vec3 fz) {
	return origin + fx * f.x + vec3(0.0, 1.0, 0.0) * f.y + fz * f.z;
}

void vertex() {
	float w = clamp(wind_state.z, 0.0, 1.0);
	vec2 d = wind_state.xy;
	vec3 fx = normalize(vec3(d.x, 0.0, d.y));
	vec3 fz = vec3(-fx.z, 0.0, fx.x);
	vec3 origin = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz + fx * 0.055; // clear of the pole
	float u = UV.x;
	float v = UV.y;
	float t = TIME;
	vec3 p = flag_space(u, v, w, t);
	// the tangents of the displaced surface, by differences
	const float e = 0.012;
	vec3 pu = flag_space(min(u + e, 1.0), v, w, t) - flag_space(max(u - e, 0.0), v, w, t);
	vec3 pv = flag_space(u, min(v + e, 1.0), w, t) - flag_space(u, max(v - e, 0.0), w, t);
	vec3 n = normalize(cross(pv, pu));
	VERTEX = to_world(p, origin, fx, fz);
	NORMAL = normalize(fx * n.x + vec3(0.0, 1.0, 0.0) * n.y + fz * n.z);
	v_fold = 1.0 - abs(n.z); // how far the surface is tilted out of the flag's plane
	v_wave = p.z / max(size.x, 0.1);
}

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
	// metres from the cloth's centre; +y up, the star's point up
	vec2 c = (UV - vec2(0.5)) * size;
	c.y = -c.y;
	float radius = 0.30 * size.y;
	float d = sd_star5(c, radius, 0.382);
	float aa = max(fwidth(d), 0.0006);
	float star = 1.0 - smoothstep(-aa, aa, d);
	// seen from behind the star reads mirrored, as on a real flag; the same
	// dye shows through, a shade duller
	vec3 col = mix(red, yellow, star);
	if (!FRONT_FACING) {
		col *= 0.9;
	}
	// weave: two fine thread directions, slightly varied
	vec2 px = UV * size / 0.0016;
	float warp = sin(px.x * 6.2831853) * 0.5 + 0.5;
	float weft = sin(px.y * 6.2831853) * 0.5 + 0.5;
	float weave = mix(warp, weft, 0.5 + 0.5 * sin(floor(px.x) * 0.7 + floor(px.y) * 1.3));
	col *= 0.965 + 0.05 * weave;
	// sewn hem: a folded edge 2.5 cm wide with a stitch line, darker where the cloth is double
	vec2 edge = min(UV * size, (vec2(1.0) - UV) * size);
	float hem_w = 0.025;
	float e_min = min(edge.x, edge.y);
	float hem = 1.0 - smoothstep(hem_w - 0.003, hem_w + 0.003, e_min);
	float stitch = smoothstep(0.0009, 0.0002, abs(e_min - hem_w * 0.55)) * step(0.5, fract((edge.x < edge.y ? UV.x * size.x : UV.y * size.y) / 0.006));
	col *= 1.0 - hem * 0.10 - stitch * 0.16;
	// the dye pools a little in the folds
	col *= 1.0 - 0.22 * clamp(v_fold * 1.6, 0.0, 1.0);
	ALBEDO = col;
	ROUGHNESS = 0.58 + 0.15 * weave;
	SPECULAR = 0.32;
	METALLIC = 0.0;
	// cotton-satin sheen at grazing angles, and light through the thin cloth
	RIM = 0.32;
	RIM_TINT = 0.6;
	BACKLIGHT = col * 0.22;
	// the weave in the normal
	vec3 nm = vec3((warp - 0.5) * 0.06, (weft - 0.5) * 0.06, 1.0);
	NORMAL_MAP = nm * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = 0.6;
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
}
