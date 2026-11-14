#[compute]
#version 450
// shaders/ocean_fft/assemble.glsl — the transformed fields of one cascade
// into the two textures shaders/ocean.gdshader samples:
//   disp  (rgba16f): x shift, height, z shift (choppy, x lambda), foam
//   slope (rgba16f): dY/dx, dY/dz on the displaced surface, Jacobian, 0
// The spectrum was centred (texel n is k index n - N/2), which multiplies
// the result by (-1)^(x+y). Foam is born where the surface folds (Jacobian
// under foam_bias) and fades over a few seconds, carried in disp.a.

layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;

layout(rgba32f, set = 0, binding = 0) uniform restrict readonly image2DArray spec_img;
layout(rgba16f, set = 0, binding = 1) uniform restrict image2DArray disp_img;
layout(rgba16f, set = 0, binding = 2) uniform restrict writeonly image2DArray slope_img;

layout(push_constant, std430) uniform Params {
	vec4 a; // lambda (choppiness), dt, foam decay (1/s), foam bias
	vec4 b; // foam gain, N, 0, 0
} p;

void main() {
	int n = int(p.b.y);
	ivec2 q = ivec2(gl_GlobalInvocationID.xy);
	if (q.x >= n || q.y >= n) {
		return;
	}
	int c = int(gl_GlobalInvocationID.z);
	float sgn = ((q.x + q.y) & 1) == 1 ? -1.0 : 1.0;
	vec4 f0 = imageLoad(spec_img, ivec3(q, 2 * c)) * sgn;
	vec4 f1 = imageLoad(spec_img, ivec3(q, 2 * c + 1)) * sgn;
	float lam = p.a.x;
	float dx = f0.x;
	float dy = f0.y;
	float dz = f0.z;
	float sx = f0.w;
	float sz = f1.x;
	float jxx = f1.y;
	float jzz = f1.z;
	float jxz = f1.w;
	float J = (1.0 + lam * jxx) * (1.0 + lam * jzz) - lam * lam * jxz * jxz;
	float prev = imageLoad(disp_img, ivec3(q, c)).a;
	float born = clamp((p.a.w - J) * p.b.x, 0.0, 1.0);
	float foam = max(prev * exp(-p.a.z * p.a.y), born);
	imageStore(disp_img, ivec3(q, c), vec4(dx * lam, dy, dz * lam, foam));
	vec2 slope = vec2(sx / max(1.0 + lam * jxx, 0.15), sz / max(1.0 + lam * jzz, 0.15));
	imageStore(slope_img, ivec3(q, c), vec4(slope, J, 0.0));
}
