#[compute]
#version 450
// shaders/ocean_fft/spectrum.glsl — the initial spectrum of one cascade
// (game/world/OceanFFT.gd): h0(k) and conj(h0(-k)) for every wave vector of
// the N x N grid (texel n -> k = (n - N/2) * 2 pi / L), a JONSWAP wind sea
// with a cos^2 spread round the wind and a little energy every way, only in
// the band [k_lo, k_hi) this cascade owns (the cascades split the spectrum).
// Run once per cascade at start.

layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;

layout(rgba32f, set = 0, binding = 0) uniform restrict writeonly image2DArray h0_img;

layout(push_constant, std430) uniform Params {
	vec4 a; // L, k_lo, k_hi, layer
	vec4 b; // wind speed (m/s), wind dir x, wind dir z, fetch (m)
	vec4 c; // JONSWAP gamma, depth (m), spread floor, seed
	vec4 d; // N, amplitude scale, swell share, 0
} p;

const float G = 9.81;
const float PI = 3.14159265359;

uint hash(uint x) {
	x ^= x >> 16;
	x *= 0x7feb352du;
	x ^= x >> 15;
	x *= 0x846ca68bu;
	x ^= x >> 16;
	return x;
}

// Two independent standard normals for texel q (Box-Muller on a hash).
vec2 gauss(uvec2 q, uint seed) {
	uint h = hash(q.x * 1973u + q.y * 9277u + seed * 26699u);
	float u1 = max(float(hash(h) & 0xffffffu) / 16777216.0, 1e-7);
	float u2 = float(hash(h ^ 0x9e3779b9u) & 0xffffffu) / 16777216.0;
	float r = sqrt(-2.0 * log(u1));
	return vec2(r * cos(2.0 * PI * u2), r * sin(2.0 * PI * u2));
}

float dispersion(float k, float depth) {
	return sqrt(G * k * tanh(min(k * depth, 20.0)));
}

float dispersion_slope(float k, float depth) {
	float th = tanh(min(k * depth, 20.0));
	float w = sqrt(G * k * th);
	return G * (th + k * depth * (1.0 - th * th)) / (2.0 * max(w, 1e-5));
}

float jonswap(float w, float U, float F, float gamma) {
	float alpha = 0.076 * pow(U * U / (F * G), 0.22);
	float wp = 22.0 * pow(G * G / (U * F), 1.0 / 3.0);
	float sigma = w <= wp ? 0.07 : 0.09;
	float r = exp(-(w - wp) * (w - wp) / (2.0 * sigma * sigma * wp * wp));
	return alpha * G * G / pow(w, 5.0) * exp(-1.25 * pow(wp / w, 4.0)) * pow(gamma, r);
}

// Energy density at wave vector kv (per unit kx, kz).
float spectrum(vec2 kv) {
	float k = length(kv);
	if (k < 1e-5 || k < p.a.y || k >= p.a.z) {
		return 0.0;
	}
	float depth = p.c.y;
	float w = dispersion(k, depth);
	float S = jonswap(w, p.b.x, p.b.w, p.c.x);
	// a long swell from the same quarter on top of the wind sea
	float wsw = 0.62; // ~10 s swell
	S += p.d.z * 0.35 * exp(-pow((w - wsw) / 0.06, 2.0)) / max(w, 0.1);
	float th = atan(kv.y, kv.x) - atan(p.b.z, p.b.y);
	float cs = cos(th);
	float D = (cs > 0.0 ? cs * cs * 2.0 / PI : 0.0) * (1.0 - p.c.z) + p.c.z / (2.0 * PI);
	// short waves spread wider than the peak
	float wp = 22.0 * pow(G * G / (p.b.x * p.b.w), 1.0 / 3.0);
	D = mix(D, 1.0 / (2.0 * PI), clamp((w / wp - 1.5) * 0.15, 0.0, 0.45));
	return S * D * dispersion_slope(k, depth) / k;
}

void main() {
	int n = int(p.d.x);
	ivec2 q = ivec2(gl_GlobalInvocationID.xy);
	if (q.x >= n || q.y >= n) {
		return;
	}
	float L = p.a.x;
	float dk = 2.0 * PI / L;
	vec2 kv = vec2(q - n / 2) * dk;
	ivec2 qn = (ivec2(n) - q) % n; // the texel of -k
	vec2 kn = vec2(qn - n / 2) * dk;
	uint seed = uint(p.c.w) + uint(p.a.w) * 7919u;
	float amp = p.d.y;
	vec2 h_k = gauss(uvec2(q), seed) * sqrt(spectrum(kv) * dk * dk * 0.5) * amp;
	vec2 h_nk = gauss(uvec2(qn), seed) * sqrt(spectrum(kn) * dk * dk * 0.5) * amp;
	imageStore(h0_img, ivec3(q, int(p.a.w)), vec4(h_k, h_nk.x, -h_nk.y));
}
