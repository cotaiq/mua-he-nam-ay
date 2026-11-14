shader_type spatial;
// Lá Chắn Tre Xanh: the jade energy dome inside the bamboo ring. A sphere
// squashed into an egg round the child. Clear where we look straight through
// it, a soft jade rim at the silhouette, a faint woven bamboo-leaf lattice
// drifting up over it, and ripples that run out from where a blow lands
// (`hit_dir`, `hit_t`). `grow` raises it from the ground, `alpha` fades it.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform float age = 0.0;
uniform float grow = 1.0;
uniform float alpha = 1.0;
uniform vec3 hit_dir = vec3(0.0, 0.0, 1.0); // object space, unit
uniform float hit_t = 9.0; // seconds since the last blow
uniform vec3 jade : source_color = vec3(0.35, 0.95, 0.55);
uniform vec3 pale : source_color = vec3(0.85, 1.0, 0.75);

varying vec3 v_obj;

void vertex() {
	v_obj = normalize(VERTEX);
	// rises from the ground (the sphere's bottom, y = -0.5, stays put)
	VERTEX.y = mix(-0.5, VERTEX.y, smoothstep(0.0, 1.0, grow));
	VERTEX.xz *= 0.65 + 0.35 * grow;
}

float tri(float x) {
	return abs(fract(x) - 0.5) * 2.0;
}

void fragment() {
	vec3 n = normalize(NORMAL);
	float facing = abs(dot(n, normalize(VIEW)));
	float rim = pow(1.0 - facing, 2.2);
	// a woven lattice of long leaf-shaped cells, drifting slowly upward
	float lon = atan(v_obj.z, v_obj.x);
	float lat = asin(clamp(v_obj.y, -1.0, 1.0));
	float u = lon * 2.0 + lat * 3.0 + age * 0.15;
	float w = lon * 2.0 - lat * 3.0 - age * 0.1;
	float cell = min(tri(u * 1.6), tri(w * 1.6));
	float lattice = 1.0 - smoothstep(0.0, 0.09, cell);
	// ripple out from the blow
	float d = acos(clamp(dot(v_obj, hit_dir), -1.0, 1.0));
	float ring = exp(-pow((d - hit_t * 3.2) * 7.0, 2.0)) * exp(-hit_t * 2.5);
	float splash = exp(-d * 4.0) * exp(-hit_t * 6.0);
	// it thins toward the ground so it never draws a hard line on the grass
	float foot = smoothstep(-0.75, -0.35, v_obj.y);
	float shimmer = 0.85 + 0.15 * sin(age * 3.0 + lat * 6.0);
	float a = (0.025 + 0.42 * rim + 0.11 * lattice * (0.3 + rim) + 0.9 * ring + 0.6 * splash) * foot * shimmer;
	ALBEDO = mix(jade, pale, clamp(rim * 0.6 + ring + splash, 0.0, 1.0)) * a * alpha * 1.4;
	ALPHA = 1.0;
}
