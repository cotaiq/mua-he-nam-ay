// Outer World flora (fix round 1): trunks, branches, pseudostems, crown
// shafts and fruit built by FloraMeshes._tube/_blob.
//   COLOR rgb: base colour (sRGB), a: ring-scar mask (1 on a ringed palm trunk)
//   UV x: around the stem (0..1), y: metres along it
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform float ring_spacing = 0.0;   // metres between leaf scars (0 = none)
uniform float ring_strength = 0.0;
uniform float streak_strength = 0.3; // vertical fibre / furrow streaks
uniform vec3 patch_color : source_color = vec3(0.8, 0.78, 0.7);
uniform float patch_strength = 0.0;  // peeling bark patches (eucalyptus)
uniform float rough = 0.85;

#include "res://shaders/cam_fade.gdshaderinc"

varying vec3 v_world;
varying float v_tint;

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_tint = INSTANCE_CUSTOM.r;
}

void fragment() {
	if (cam_fade_discard(v_world, CAMERA_POSITION_WORLD, FRAGCOORD.xy)) {
		discard;
	}
	vec3 base = pow(max(COLOR.rgb, vec3(0.0)), vec3(2.2));
	float mask = COLOR.a;
	vec2 uv = UV;
	float n1 = texture(noise_tex, vec2(uv.x * 2.0, uv.y * 0.07)).r;
	float n2 = texture(noise_tex, vec2(uv.x * 3.0, uv.y * 0.6)).g;
	float n3 = texture(noise_tex, vec2(uv.x * 1.0, uv.y * 0.18)).b;
	vec3 col = base * (1.0 - streak_strength * 0.5 + streak_strength * n1) * (0.92 + 0.16 * n2);
	float ao = 1.0;
	if (ring_spacing > 0.0) {
		float rp = uv.y / ring_spacing + n2 * 0.35;
		float f = fract(rp);
		float fade = 1.0 - smoothstep(0.25, 0.6, fwidth(rp));
		float groove = exp(-pow((f - 0.5) / 0.07, 2.0));
		float lip = exp(-pow((f - 0.62) / 0.06, 2.0));
		col *= 1.0 - ring_strength * groove * mask * fade;
		col *= 1.0 + 0.12 * lip * mask * fade;
		ao -= 0.35 * groove * mask * fade;
	}
	float pch = smoothstep(0.48, 0.56, n3 + n2 * 0.25);
	col = mix(col, patch_color * (0.9 + 0.2 * n1), pch * patch_strength * mask);
	ALBEDO = col * mix(0.92, 1.08, v_tint);
	ROUGHNESS = rough;
	SPECULAR = 0.3;
	AO = ao;
}
