// Shared by the VFX-wave shaders (Cau Nuoc, Loc Gio): cheap hash noise.
float vfx_hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vfx_hash11(float x) {
	return fract(sin(x * 127.1) * 43758.5453);
}

float vfx_vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = vfx_hash21(i);
	float b = vfx_hash21(i + vec2(1.0, 0.0));
	float c = vfx_hash21(i + vec2(0.0, 1.0));
	float d = vfx_hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float vfx_fbm(vec2 p) {
	float s = 0.0;
	float a = 0.5;
	for (int i = 0; i < 3; i++) {
		s += a * vfx_vnoise(p);
		p = p * 2.03 + vec2(17.1, 9.2);
		a *= 0.5;
	}
	return s;
}

float vfx_hash31(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.x + p.y) * p.z);
}

float vfx_vnoise3(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float n000 = vfx_hash31(i);
	float n100 = vfx_hash31(i + vec3(1.0, 0.0, 0.0));
	float n010 = vfx_hash31(i + vec3(0.0, 1.0, 0.0));
	float n110 = vfx_hash31(i + vec3(1.0, 1.0, 0.0));
	float n001 = vfx_hash31(i + vec3(0.0, 0.0, 1.0));
	float n101 = vfx_hash31(i + vec3(1.0, 0.0, 1.0));
	float n011 = vfx_hash31(i + vec3(0.0, 1.0, 1.0));
	float n111 = vfx_hash31(i + vec3(1.0, 1.0, 1.0));
	return mix(mix(mix(n000, n100, f.x), mix(n010, n110, f.x), f.y),
		mix(mix(n001, n101, f.x), mix(n011, n111, f.x), f.y), f.z);
}
