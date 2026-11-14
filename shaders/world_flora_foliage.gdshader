// Outer World Task 4: world flora variant of realism_foliage.gdshader.
// Identical leaf-card shading, plus a per-MultiMesh-instance tint read from
// INSTANCE_CUSTOM.r (the scatter record's `tint` field), so a single baked
// species/variant mesh still shows colour variation per placed tree. A
// separate file so realism_foliage.gdshader (used by the core mountain
// zone, drawn without per-instance custom data) is untouched.
shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx, depth_draw_opaque;

uniform sampler2D leaf_atlas : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D leaf_normal : filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform float alpha_cut = 0.42;
uniform float wind = 1.0;
uniform float u_time;
uniform bool use_palette = true; // false for the needle / grass-leaf species (pine, casuarina, bamboo) and shrubs

#include "res://shaders/cam_fade.gdshaderinc"
#include "res://shaders/foliage_palette.gdshaderinc"

varying float v_ao;
varying vec3 v_world;
varying float v_pick; // 0..1 per tree: its palette
varying float v_tint; // INSTANCE_CUSTOM is vertex-stage only; carry it to fragment()

#include "res://shaders/skill_force.gdshaderinc"

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float gust = texture(noise_tex, wp.xz * 0.01 + TIME * vec2(0.015, 0.01)).r;
	float outer = COLOR.a;
	float sway = sin(TIME * 1.3 + wp.x * 0.2 + wp.z * 0.15) * (0.4 + gust);
	float flutter = sin(TIME * 7.0 + (wp.x + wp.y * 3.0) * 4.0) * 0.012;
	vec3 offset = vec3(sway * 0.06, flutter, cos(TIME * 1.1 + wp.x * 0.13) * 0.04 * (0.4 + gust)) * outer * wind;
	// a technique's shock wave bends the crown away and lets it wobble back (SkillForces)
	vec3 blast = skill_force(wp.xz);
	if (blast.z > 0.001) {
		vec2 bd = normalize(blast.xy + vec2(0.0001));
		offset += vec3(bd.x, -0.15, bd.y) * skill_force_wobble(wp.xz) * 0.45 * (0.35 + outer);
	}
	VERTEX += inverse(mat3(MODEL_MATRIX)) * offset;
	v_ao = outer;
	v_world = wp + offset;
	v_pick = use_palette ? palette_hash(MODEL_MATRIX[3].xz * 0.37) : -1.0;
	v_tint = INSTANCE_CUSTOM.r;
}

void fragment() {
	if (cam_fade_discard(v_world, CAMERA_POSITION_WORLD, FRAGCOORD.xy)) {
		discard;
	}
	vec4 a = texture(leaf_atlas, UV);
	vec4 n = texture(leaf_normal, UV);
	vec3 col = pow(COLOR.rgb, vec3(2.2)) * a.rgb * vec3(0.74, 0.88, 0.56);
	col *= mix(0.72, 1.1, v_tint);
	if (v_pick >= 0.0) {
		col = palette_apply(col, v_pick, texture(noise_tex, v_world.xz * 0.9 + v_world.y * 0.4).g);
	}
	float ao = mix(0.28, 1.0, v_ao);
	ALBEDO = col;
	ALPHA = a.a;
	ALPHA_SCISSOR_THRESHOLD = alpha_cut;
	ROUGHNESS = 0.58;
	SPECULAR = 0.38;
	AO = ao;
	AO_LIGHT_AFFECT = 0.5;
	BACKLIGHT = col * (0.38 + 0.4 * n.b) * ao;
	NORMAL_MAP = vec3(n.rg, 1.0);
	NORMAL_MAP_DEPTH = 0.6;
}
