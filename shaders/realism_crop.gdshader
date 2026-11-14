shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;
// Garden crops (3c Task 2, CropMeshes.gd): real leaf / stem / fruit geometry
// with per-vertex colour (sRGB). COLOR.a = how freely the vertex sways (0 root or
// fruit, 1 leaf tip). UV.x runs across a leaf blade (0.5 = midrib) and UV.y
// along it; stems and fruit use UV (0, 0), which disables the vein pattern.

uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform float wind_strength = 0.035;
uniform float translucency = 0.4;
uniform float vein_strength = 0.4;
uniform float roughness_value = 0.62;
uniform float specular_value = 0.38;

varying vec3 v_world;
varying float v_flex;

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float gust = texture(noise_tex, wp.xz * 0.02 + TIME * vec2(0.021, 0.013)).r;
	vec2 sway = vec2(sin(TIME * 1.7 + wp.x * 0.9 + wp.z * 0.4), cos(TIME * 1.3 + wp.z * 0.8 + wp.x * 0.3)) * (0.3 + gust * 1.2);
	vec2 flutter = vec2(sin(TIME * 5.3 + wp.x * 9.0 + wp.z * 4.0), cos(TIME * 4.7 + wp.z * 8.0)) * 0.22;
	float f = COLOR.a;
	VERTEX.xz += (sway + flutter) * wind_strength * f;
	VERTEX.y -= length(sway) * wind_strength * f * 0.25;
	v_world = wp;
	v_flex = f;
}

void fragment() {
	vec3 col = pow(COLOR.rgb, vec3(2.2)); // authored in sRGB
	float u = UV.x - 0.5;
	float leafy = step(0.001, UV.x + UV.y);
	float rib = (1.0 - smoothstep(0.0, 0.035, abs(u))) * leafy;
	float veins = smoothstep(0.86, 1.0, sin((UV.y * 9.0 - abs(u) * 7.0) * 3.14159)) * step(0.05, abs(u)) * leafy;
	float var = texture(noise_tex, v_world.xz * 0.9 + v_world.y * 0.5).g;
	col *= 0.88 + 0.24 * var;
	col = mix(col, col * vec3(1.22, 1.28, 1.02) + vec3(0.008, 0.012, 0.0), clamp(rib * 0.9 + veins * 0.35, 0.0, 1.0) * vein_strength);
	// the leaf edge is a touch lighter and thinner (more light through it)
	col *= mix(1.0, 1.08, smoothstep(0.35, 0.5, abs(u)) * leafy);
	if (dot(NORMAL, VIEW) < 0.0) {
		NORMAL = -NORMAL;
	}
	ALBEDO = col;
	ROUGHNESS = roughness_value;
	SPECULAR = specular_value;
	BACKLIGHT = col * translucency * leafy;
	AO = mix(0.8, 1.0, clamp(v_flex * 2.0, 0.0, 1.0));
	AO_LIGHT_AFFECT = 0.4;
}
