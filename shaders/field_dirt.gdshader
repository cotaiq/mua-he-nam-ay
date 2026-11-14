shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;
// The kids' football ground behind the school (game/life/FootballField.gd):
// trodden yellow-brown earth that thins into the lawn at its ragged edge.
// COLOR.r = how much earth (1 in the middle, 0 at the edge),
// COLOR.g = how trodden (the middle and the goal mouths: darker, packed).
// Where the earth runs out the fragment is discarded and the lawn under it
// (and its grass blades) shows.

uniform sampler2DArray albedo_layers : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray pack_layers : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform vec3 earth_color : source_color = vec3(0.67, 0.6, 0.47);
uniform vec3 packed_color : source_color = vec3(0.58, 0.51, 0.4);
uniform vec3 grass_color : source_color = vec3(0.36, 0.44, 0.2);

varying vec3 v_pos;

void vertex() {
	v_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float lum(vec3 c) {
	return dot(c, vec3(0.2126, 0.7152, 0.0722));
}

void fragment() {
	vec2 p = v_pos.xz;
	float n1 = texture(noise_tex, p * 0.045).r;
	float n2 = texture(noise_tex, p * 0.19 + 0.3).g;
	float n3 = texture(noise_tex, p * 0.9 + 0.7).b;
	float patch = n1 * 0.55 + n2 * 0.35 + n3 * 0.1;
	// earth vs weeds: the vertex amount, broken up by the patches
	float earth = smoothstep(0.32, 0.62, COLOR.r + (patch - 0.5) * 0.75);
	float edge = COLOR.r + (patch - 0.5) * 1.2 + (n3 - 0.5) * 0.4;
	if (edge < 0.08) {
		discard;
	}
	vec4 dirt = texture(albedo_layers, vec3(p / 3.2, 1.0));
	vec4 dirt_pk = texture(pack_layers, vec3(p / 3.2, 1.0));
	vec4 grass = texture(albedo_layers, vec3(p / 2.2, 0.0));
	vec4 grass_pk = texture(pack_layers, vec3(p / 2.2, 0.0));
	float trod = clamp(COLOR.g * (0.75 + n2 * 0.5), 0.0, 1.0);
	vec3 base = mix(earth_color, packed_color, trod);
	// the photo texture's detail, re-tinted to this ground's colour
	// two scales of the photo detail, the finer one turned, so no tile repeats
	vec2 q = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * p;
	float detail = mix(lum(dirt.rgb), lum(texture(albedo_layers, vec3(q / 1.3, 1.0)).rgb), 0.45);
	vec3 soil = base * clamp(0.55 + detail / 0.45 * 0.45, 0.8, 1.15);
	soil *= 0.9 + n1 * 0.2;
	// dust: paler, flatter on the high, dry spots
	soil = mix(soil, base * 1.18, smoothstep(0.55, 0.85, n2) * (1.0 - trod) * 0.5);
	// pebbles and grit
	float grit = smoothstep(0.82, 0.9, texture(noise_tex, p * 3.7).r);
	soil = mix(soil, soil * vec3(0.72, 0.7, 0.66), grit * 0.6);
	vec3 weeds = grass_color * (lum(grass.rgb) / 0.3) * (0.85 + n1 * 0.3);
	vec3 albedo = mix(weeds, soil, earth);
	ALBEDO = clamp(albedo, 0.0, 1.0);
	vec4 pk = mix(grass_pk, dirt_pk, earth);
	vec2 nxy = (pk.rg * 2.0 - 1.0) * mix(0.8, 1.2, earth);
	NORMAL_MAP = vec3(nxy * 0.5 + 0.5, 1.0);
	ROUGHNESS = mix(0.8, 0.96, earth);
	SPECULAR = 0.3;
	AO = pk.a;
	AO_LIGHT_AFFECT = 0.3;
}
