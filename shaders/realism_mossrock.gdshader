shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx, depth_draw_opaque;
// Mossy stone and wood around Hang Dơi (game/mountain/CaveJungle.gd): the
// cave mouth's rim blocks and fallen boulders, fallen jungle logs and moss
// cushions. A triplanar base layer (rock or bark) tinted to base_color, with
// the moss of cave_moss.gdshaderinc grown over its up-facing parts
// (moss_bias raises it everywhere: 1 = a moss cushion).

uniform sampler2DArray albedo_layers : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray pack_layers : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform int layer_base = 8;
uniform float luma_base = 0.45;
uniform float tile = 3.0;
uniform vec3 base_color : source_color = vec3(0.55, 0.5, 0.42);
uniform float normal_strength = 1.6;

#include "res://shaders/cave_moss.gdshaderinc"

varying vec3 v_world;
varying vec3 v_wnormal;

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_wnormal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

vec3 unpack_n(vec4 p, float strength) {
	vec2 xy = (p.rg * 2.0 - 1.0) * strength;
	return vec3(xy, sqrt(max(0.0, 1.0 - dot(xy, xy))));
}

void fragment() {
	vec3 p = v_world;
	vec3 n = normalize(v_wnormal);
	vec3 w = pow(abs(n), vec3(4.0));
	w /= (w.x + w.y + w.z);
	float sc = 1.0 / tile;
	vec4 ax = texture(albedo_layers, vec3(p.zy * sc, float(layer_base)));
	vec4 ay = texture(albedo_layers, vec3(p.xz * sc, float(layer_base)));
	vec4 az = texture(albedo_layers, vec3(p.xy * sc, float(layer_base)));
	vec4 px = texture(pack_layers, vec3(p.zy * sc, float(layer_base)));
	vec4 py = texture(pack_layers, vec3(p.xz * sc, float(layer_base)));
	vec4 pz = texture(pack_layers, vec3(p.xy * sc, float(layer_base)));
	vec4 a = ax * w.x + ay * w.y + az * w.z;
	vec4 pk = px * w.x + py * w.y + pz * w.z;
	float l = dot(a.rgb, vec3(0.2126, 0.7152, 0.0722));
	vec3 col = mix(a.rgb, base_color * (l / max(luma_base, 0.02)), 0.7);
	float macro = texture(noise_tex, p.xz * 0.23 + p.y * 0.11).g;
	col *= 0.85 + macro * 0.3;
	// damp, darker undersides
	col *= mix(0.72, 1.0, smoothstep(-0.6, 0.3, n.y));

	float moss = moss_weight(p, n, a.a);
	col = mix(col, moss_albedo(p, n), moss);

	vec3 tnx = unpack_n(px, normal_strength);
	vec3 tny = unpack_n(py, normal_strength * 0.8);
	vec3 tnz = unpack_n(pz, normal_strength);
	tnx = vec3(tnx.xy + n.zy, abs(tnx.z) * n.x);
	tny = vec3(tny.xy + n.xz, abs(tny.z) * n.y);
	tnz = vec3(tnz.xy + n.xy, abs(tnz.z) * n.z);
	vec3 wn = normalize(tnx.zyx * w.x + tny.xzy * w.y + tnz.xyz * w.z);
	wn = normalize(mix(wn, n, moss * 0.7));

	ALBEDO = clamp(col, 0.0, 1.0);
	ROUGHNESS = mix(clamp(pk.b * 1.05, 0.4, 1.0), 0.95, moss);
	SPECULAR = mix(0.4, 0.25, moss);
	AO = mix(pk.a, 1.0, 0.4);
	AO_LIGHT_AFFECT = 0.3;
	BACKLIGHT = moss_albedo(p, n) * moss * 0.15;
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
}
