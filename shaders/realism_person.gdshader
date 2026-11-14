shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
// Quaternius base body with clothing painted per bone region.
// COLOR.r shirt, COLOR.g trousers, COLOR.b shoes, COLOR.a red scarf (baked
// from bone weights in RealismCharacters.gd).

uniform sampler2D skin_albedo : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D skin_normal : hint_normal, filter_linear_mipmap_anisotropic;
uniform sampler2D skin_rough : hint_default_white, filter_linear_mipmap;
uniform sampler2DArray albedo_layers : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray pack_layers : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 skin_tint : source_color = vec3(1.0);
uniform vec3 shirt_color : source_color = vec3(0.8);
uniform vec3 pants_color : source_color = vec3(0.2, 0.25, 0.35);
uniform vec3 shoe_color : source_color = vec3(0.15, 0.13, 0.12);
uniform vec3 scarf_color : source_color = vec3(0.62, 0.08, 0.07);
uniform float cloth_scale = 7.0;

varying vec4 v_region;

void vertex() {
	v_region = COLOR;
	// garments sit slightly proud of the skin
	VERTEX += NORMAL * (COLOR.r * 0.016 + COLOR.g * 0.02 + COLOR.b * 0.012 + COLOR.a * 0.02);
}

void fragment() {
	vec4 skin = texture(skin_albedo, UV);
	vec3 skin_n = texture(skin_normal, UV).rgb;
	float skin_r = texture(skin_rough, UV).r;
	vec4 fab = texture(albedo_layers, vec3(UV * cloth_scale, 7.0));
	vec4 fab_p = texture(pack_layers, vec3(UV * cloth_scale, 7.0));
	float weave = dot(fab.rgb, vec3(0.333)) / 0.7;
	vec4 w = smoothstep(vec4(0.35), vec4(0.65), v_region);
	float cloth = clamp(w.r + w.g + w.b + w.a, 0.0, 1.0);
	vec3 garment = (shirt_color * w.r + pants_color * w.g + shoe_color * w.b + scarf_color * w.a) / max(w.r + w.g + w.b + w.a, 0.001);
	garment *= mix(1.0, weave, 1.0 - w.b * 0.7);
	vec3 col = mix(skin.rgb * skin_tint, garment, cloth);
	ALBEDO = col;
	float cloth_rough = mix(0.9, 0.55, w.b);
	ROUGHNESS = mix(skin_r * 0.85 + 0.1, cloth_rough, cloth);
	SPECULAR = mix(0.5, 0.35, cloth);
	vec3 fn = vec3(fab_p.rg, 1.0);
	NORMAL_MAP = mix(skin_n, mix(fn, vec3(0.5, 0.5, 1.0), w.b * 0.8), cloth);
	NORMAL_MAP_DEPTH = mix(1.0, 0.8, cloth);
	SSS_STRENGTH = (1.0 - cloth) * 0.45;
	// cloth sheen / skin edge light: a soft fresnel rim picking up the sky,
	// so figures separate from the ground instead of reading as flat cutouts
	RIM = mix(0.18, 0.38, cloth);
	RIM_TINT = mix(0.35, 0.65, cloth);
	AO = mix(1.0, fab_p.a, cloth * 0.6);
}
