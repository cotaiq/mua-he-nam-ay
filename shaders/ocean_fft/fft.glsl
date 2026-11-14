#[compute]
#version 450
// shaders/ocean_fft/fft.glsl — inverse FFT of every row (vertical = 0) or
// every column (vertical = 1) of every layer, in place: one workgroup per
// line, the line held in shared memory, radix-2 Stockham (self-sorting:
// natural order in and out, no bit reversal). Each texel holds two complex
// numbers (xy, zw) that are transformed together. N = 256 (OceanFFT.N).

#define N 256u
#define HALF 128u

layout(local_size_x = 128, local_size_y = 1, local_size_z = 1) in;

layout(rgba32f, set = 0, binding = 0) uniform restrict image2DArray spec_img;

layout(push_constant, std430) uniform Params {
	uvec4 a; // vertical, 0, 0, 0
} p;

shared vec4 buf[2][N];

vec2 cmul(vec2 x, vec2 y) {
	return vec2(x.x * y.x - x.y * y.y, x.x * y.y + x.y * y.x);
}

ivec3 at(uint i) {
	uint line = gl_WorkGroupID.y;
	int layer = int(gl_WorkGroupID.z);
	return p.a.x == 0u ? ivec3(int(i), int(line), layer) : ivec3(int(line), int(i), layer);
}

void main() {
	uint t = gl_LocalInvocationID.x;
	buf[0][t] = imageLoad(spec_img, at(t));
	buf[0][t + HALF] = imageLoad(spec_img, at(t + HALF));
	barrier();
	uint src = 0u;
	for (uint s = 1u; s < N; s <<= 1u) {
		uint k = t & (s - 1u);
		vec4 u0 = buf[src][t];
		vec4 u1 = buf[src][t + HALF];
		float ang = 3.14159265359 * float(k) / float(s); // inverse: e^{+i pi k / s}
		vec2 w = vec2(cos(ang), sin(ang));
		u1 = vec4(cmul(u1.xy, w), cmul(u1.zw, w));
		uint j = ((t - k) << 1u) + k;
		buf[1u - src][j] = u0 + u1;
		buf[1u - src][j + s] = u0 - u1;
		src = 1u - src;
		barrier();
	}
	imageStore(spec_img, at(t), buf[src][t]);
	imageStore(spec_img, at(t + HALF), buf[src][t + HALF]);
}
