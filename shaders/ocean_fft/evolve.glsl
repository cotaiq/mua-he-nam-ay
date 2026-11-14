#[compute]
#version 450
// shaders/ocean_fft/evolve.glsl — one cascade's spectrum at time t
// (game/world/OceanFFT.gd): h(k, t) = h0(k) e^{iwt} + conj(h0(-k)) e^{-iwt},
// and from it the eight real fields the surface needs, two real fields per
// complex number (A + iB, both real after the inverse FFT):
//   layer 2c:   (Dx + i Dy, Dz + i dY/dx)
//   layer 2c+1: (dY/dz + i dDx/dx, dDz/dz + i dDx/dz)
// D = i k/|k| h is the choppy sideways shift (toward the crests).

layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;

layout(rgba32f, set = 0, binding = 0) uniform restrict readonly image2DArray h0_img;
layout(rgba32f, set = 0, binding = 1) uniform restrict writeonly image2DArray spec_img;

layout(push_constant, std430) uniform Params {
	vec4 a; // L, time, cascade, depth
	vec4 b; // N, 0, 0, 0
} p;

const float G = 9.81;
const float PI = 3.14159265359;

vec2 cmul(vec2 x, vec2 y) {
	return vec2(x.x * y.x - x.y * y.y, x.x * y.y + x.y * y.x);
}

vec2 times_i(vec2 x) {
	return vec2(-x.y, x.x);
}

void main() {
	int n = int(p.b.x);
	ivec2 q = ivec2(gl_GlobalInvocationID.xy);
	if (q.x >= n || q.y >= n) {
		return;
	}
	int c = int(p.a.z);
	vec2 kv = vec2(q - n / 2) * (2.0 * PI / p.a.x);
	float k = length(kv);
	if (k < 1e-5) {
		imageStore(spec_img, ivec3(q, 2 * c), vec4(0.0));
		imageStore(spec_img, ivec3(q, 2 * c + 1), vec4(0.0));
		return;
	}
	vec4 h0 = imageLoad(h0_img, ivec3(q, c));
	float w = sqrt(G * k * tanh(min(k * p.a.w, 20.0)));
	float ph = w * p.a.y;
	vec2 e = vec2(cos(ph), sin(ph));
	vec2 h = cmul(h0.xy, e) + cmul(h0.zw, vec2(e.x, -e.y));
	vec2 ih = times_i(h);
	vec2 kh = kv / k;
	vec2 dx = ih * kh.x;
	vec2 dz = ih * kh.y;
	vec2 sx = ih * kv.x;
	vec2 sz = ih * kv.y;
	vec2 jxx = -h * (kv.x * kh.x);
	vec2 jzz = -h * (kv.y * kh.y);
	vec2 jxz = -h * (kv.x * kh.y);
	imageStore(spec_img, ivec3(q, 2 * c), vec4(dx + times_i(h), dz + times_i(sx)));
	imageStore(spec_img, ivec3(q, 2 * c + 1), vec4(sz + times_i(jxx), jzz + times_i(jxz)));
}
