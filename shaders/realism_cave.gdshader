shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx, depth_draw_opaque, cull_back;
// Cave rock (game/mountain/Cave.gd): the same triplanar tan/grey rock recipe
// as the mountain terrain (realism_mountain.gdshader) so the portal rock and
// the cliff it sits in read as one stone, plus what a cave adds:
//  COLOR.r  depth into the cave, 0 at the mouth .. 1 deep inside. Sky and GI
//           light (the ambient term) fade out with it through AO, so the
//           inside is pitch black unless a real light (the flashlight, the
//           sun through the mouth) reaches it.
//  COLOR.g  wetness: darker, glossier stone, seeping walls and the floor.
//  COLOR.b  glowing moss: a faint blue-green emission in damp hollows.
// A floor sediment layer (mud/dirt) covers the up-facing surfaces.

uniform sampler2DArray albedo_layers : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray pack_layers : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform int layer_rock = 8;
uniform int layer_concrete = 6;
uniform int layer_mud = 10;
uniform int layer_dirt = 1;
uniform float luma_rock = 0.45;
uniform float luma_dirt = 0.46;
uniform vec3 rock_tan : source_color = vec3(0.62, 0.53, 0.41);
uniform vec3 rock_grey : source_color = vec3(0.5, 0.49, 0.46);
uniform vec3 floor_color : source_color = vec3(0.52, 0.43, 0.31);
uniform vec3 moss_color : source_color = vec3(0.35, 0.95, 0.72);
uniform float moss_energy = 0.22;
uniform float depth_dark = 1.0; // 1: the ambient term is gone at COLOR.r = 1

#include "res://shaders/cave_moss.gdshaderinc"

varying vec3 v_world;
varying vec3 v_wnormal;

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_wnormal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

vec3 tint_layer(vec3 tex, vec3 base, float tint, float luma) {
	float l = dot(tex, vec3(0.2126, 0.7152, 0.0722));
	return mix(tex, base * (l / max(luma, 0.02)), tint);
}

vec3 unpack_n(vec4 p, float strength) {
	vec2 xy = (p.rg * 2.0 - 1.0) * strength;
	return vec3(xy, sqrt(max(0.0, 1.0 - dot(xy, xy))));
}

void fragment() {
	vec3 p = v_world;
	vec3 n = normalize(v_wnormal);
	float n1 = texture(noise_tex, p.xz * 0.043 + p.y * 0.021).r;
	float n2 = texture(noise_tex, p.xz * 0.17 + p.y * 0.09 + 0.3).g;
	float n3 = texture(noise_tex, p.xz * 0.009 + p.y * 0.004).b;

	vec3 w = pow(abs(n), vec3(4.0));
	w /= (w.x + w.y + w.z);
	float rs = 1.0 / 18.0;
	float cs = 1.0 / 4.5;
	vec4 rx = texture(albedo_layers, vec3(p.zy * rs, float(layer_rock)));
	vec4 ry = texture(albedo_layers, vec3(p.xz * rs, float(layer_rock)));
	vec4 rz = texture(albedo_layers, vec3(p.xy * rs, float(layer_rock)));
	vec4 cx = texture(albedo_layers, vec3(p.zy * cs, float(layer_concrete)));
	vec4 cy = texture(albedo_layers, vec3(p.xz * cs * 1.7, float(layer_mud)));
	vec4 cz = texture(albedo_layers, vec3(p.xy * cs, float(layer_concrete)));
	vec4 prx = textureLod(pack_layers, vec3(p.zy * rs, float(layer_rock)), 3.5);
	vec4 pry = textureLod(pack_layers, vec3(p.xz * rs, float(layer_rock)), 3.5);
	vec4 prz = textureLod(pack_layers, vec3(p.xy * rs, float(layer_rock)), 3.5);
	vec4 pcx = texture(pack_layers, vec3(p.zy * cs, float(layer_concrete)));
	vec4 pcz = texture(pack_layers, vec3(p.xy * cs, float(layer_concrete)));
	vec3 rock_big = rx.rgb * w.x + ry.rgb * w.y + rz.rgb * w.z;
	vec3 rock_soft = textureLod(albedo_layers, vec3(p.zy * rs, float(layer_rock)), 5.0).rgb * w.x
		+ textureLod(albedo_layers, vec3(p.xz * rs, float(layer_rock)), 5.0).rgb * w.y
		+ textureLod(albedo_layers, vec3(p.xy * rs, float(layer_rock)), 5.0).rgb * w.z;
	rock_big = max(rock_big, rock_soft * 0.93);
	vec3 rock_fine = cx.rgb * w.x + cy.rgb * w.y + cz.rgb * w.z;
	vec3 rock_rgb = mix(rock_big, rock_fine * vec3(1.02, 0.98, 0.92), 0.55);
	float rock_h = rx.a * w.x + ry.a * w.y + rz.a * w.z;
	float band = sin(p.y * 2.1 + n1 * 5.0 + n3 * 3.0);
	rock_rgb *= 0.92 + 0.12 * smoothstep(-0.3, 0.8, band);
	vec4 rock_p = prx * w.x + pry * w.y + prz * w.z;
	rock_p.rg = mix(rock_p.rg, (pcx.rg * w.x + pcz.rg * w.z + pry.rg * w.y), 0.4);
	vec3 rock_base = mix(rock_tan, rock_grey, smoothstep(0.45, 0.9, n3 + p.y * 0.003));
	vec3 col = tint_layer(rock_rgb, rock_base, 0.72, luma_rock);
	float side_w = 1.0 - w.y;
	float jn = texture(noise_tex, vec2((p.x + p.z) * 0.021 + n2 * 0.05, p.y * 0.008)).r;
	float joint = 1.0 - smoothstep(0.0, 0.012, abs(jn - 0.5));
	joint *= smoothstep(0.45, 0.65, texture(noise_tex, p.xz * 0.013 + 0.61).g);
	col *= 1.0 - joint * side_w * 0.35;

	// floor sediment on up-facing stone
	vec4 a_dirt = texture(albedo_layers, vec3(p.xz / 3.5, float(layer_dirt)));
	vec4 a_mud = texture(albedo_layers, vec3(p.xz / 3.0, float(layer_mud)));
	vec4 p_dirt = texture(pack_layers, vec3(p.xz / 3.5, float(layer_dirt)));
	float floor_w = smoothstep(0.55, 0.85, n.y + (a_dirt.a - 0.5) * 0.3 + (n2 - 0.5) * 0.2);
	vec3 col_floor = tint_layer(mix(a_dirt.rgb, a_mud.rgb, 0.5 + n2 * 0.3), floor_color, 0.65, luma_dirt);
	col = mix(col, col_floor * mix(1.0, 0.72, COLOR.r), floor_w); // darker, muddier deeper in

	float wet = clamp(COLOR.g + smoothstep(0.62, 0.8, n1) * 0.35 * side_w, 0.0, 1.0);
	col *= mix(1.0, 0.58, wet);
	float macro = texture(noise_tex, p.xz * 0.061 + p.y * 0.05).g;
	col *= 0.86 + macro * 0.28;
	// daylight moss on the walls and roof of the entrance, gone a few metres in
	float day_moss = moss_weight(p, n, rock_h) * (1.0 - floor_w) * (1.0 - smoothstep(0.02, 0.14, COLOR.r));
	col = mix(col, moss_albedo(p, n), day_moss);

	vec3 tnx = unpack_n(mix(prx, pcx, 0.6), 1.7);
	vec3 tny = unpack_n(mix(pry, p_dirt, floor_w), 1.1);
	vec3 tnz = unpack_n(mix(prz, pcz, 0.6), 1.7);
	tnx = vec3(tnx.xy + n.zy, abs(tnx.z) * n.x);
	tny = vec3(tny.xy + n.xz, abs(tny.z) * n.y);
	tnz = vec3(tnz.xy + n.xy, abs(tnz.z) * n.z);
	vec3 wn = normalize(tnx.zyx * w.x + tny.xzy * w.y + tnz.xyz * w.z);

	float depth = clamp(COLOR.r * depth_dark, 0.0, 1.0);
	float ao_tex = mix(rock_p.a, 1.0, 0.5);
	ALBEDO = clamp(col, 0.0, 1.0);
	ROUGHNESS = clamp(mix(mix(rock_p.b, p_dirt.b, floor_w) * 1.05, 0.22, wet * 0.8), 0.18, 1.0);
	SPECULAR = mix(0.4, 0.6, wet);
	// the sky and GI light cannot reach deep rock: the ambient term goes with depth
	AO = ao_tex * (1.0 - depth);
	AO_LIGHT_AFFECT = 0.25;
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
	float moss = COLOR.b * smoothstep(0.55, 0.8, texture(noise_tex, p.xz * 2.6 + p.y * 2.1).r);
	ALBEDO = mix(ALBEDO, ALBEDO * vec3(0.6, 0.85, 0.62), clamp(COLOR.b, 0.0, 1.0));
	EMISSION = moss_color * moss * moss_energy;
}
