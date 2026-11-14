shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx, depth_draw_opaque;
// Uber PBR surface for the imported flat-colour scene. Each material picks a
// "top" layer (upward faces) and a "side" layer from a 16-layer texture array
// and samples them triplanar in world (or object) space, so no UVs are needed.
// The original flat colour tints the detail texture by `tint_*`.

uniform sampler2DArray albedo_layers : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray pack_layers : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;

uniform vec3 base_color : source_color = vec3(0.8);
uniform bool use_vertex_color = false;
uniform int layer_top = 2;
uniform int layer_side = 2;
uniform float scale_top = 0.5;
uniform float scale_side = 0.5;
uniform float tint_top = 1.0;
uniform float tint_side = 1.0;
uniform float luma_top = 0.5;
uniform float luma_side = 0.5;
uniform float top_start = 0.55;
uniform float top_end = 0.8;
uniform float normal_strength = 1.0;
uniform float roughness_scale = 1.0;
uniform float roughness_offset = 0.0;
uniform float metallic_value = 0.0;
uniform float specular_value = 0.5;
uniform float sss_strength = 0.0;
uniform float macro_strength = 0.12;
uniform float grime = 0.0;
uniform float ground_level = 0.0;
uniform bool object_space = false;
uniform bool slope_aligned_top = false;
uniform vec3 emission_color : source_color = vec3(0.0);
uniform float emission_energy = 0.0;
uniform float wetness = 0.0;
uniform bool varied_top = true; // break the top layer's tiling (random offsets per noise cell)
uniform bool meadow = false; // a lawn / field: dry, lush, bare and flowering patches over the grass

varying vec3 v_pos;
varying vec3 v_nrm;

void vertex() {
	if (object_space) {
		v_pos = VERTEX;
		v_nrm = NORMAL;
	} else {
		v_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
		v_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	}
}

vec3 unpack_normal(vec4 p) {
	vec2 xy = (p.rg * 2.0 - 1.0) * normal_strength;
	return vec3(xy, sqrt(max(0.0, 1.0 - dot(xy, xy))));
}

// Texture variation without visible repeats (after Inigo Quilez, "texture
// repetition"): a slow noise picks one of 8 random offsets of the tile, two
// neighbouring offsets are blended, gradients come from the unshifted uv so the
// mip level is stable.
void tile_free(vec2 uv, out vec2 uva, out vec2 uvb, out float t) {
	float k = texture(noise_tex, uv * 0.031).r;
	float l = k * 8.0;
	float ia = floor(l);
	t = fract(l);
	uva = uv + sin(vec2(3.0, 7.0) * ia);
	uvb = uv + sin(vec2(3.0, 7.0) * (ia + 1.0));
}

vec3 tint_layer(vec3 tex, vec3 base, float tint, float luma) {
	float l = dot(tex, vec3(0.2126, 0.7152, 0.0722));
	return mix(tex, base * (l / max(luma, 0.02)), tint);
}

void fragment() {
	vec3 n = normalize(v_nrm);
	vec3 base = base_color;
	if (use_vertex_color) {
		base = pow(COLOR.rgb, vec3(2.2));
	}
	vec3 w = pow(abs(n), vec3(4.0));
	w /= (w.x + w.y + w.z);
	float top_mask = smoothstep(top_start, top_end, n.y);

	// side projections (X and Z planes)
	vec2 uv_x = v_pos.zy * scale_side;
	vec2 uv_z = v_pos.xy * scale_side;
	vec4 ax = texture(albedo_layers, vec3(uv_x, float(layer_side)));
	vec4 az = texture(albedo_layers, vec3(uv_z, float(layer_side)));
	vec4 px = texture(pack_layers, vec3(uv_x, float(layer_side)));
	vec4 pz = texture(pack_layers, vec3(uv_z, float(layer_side)));

	// top projection, optionally aligned to the slope (roofs)
	vec2 uv_y;
	vec3 slope_t = vec3(1.0, 0.0, 0.0);
	vec3 slope_b = vec3(0.0, 0.0, 1.0);
	if (slope_aligned_top && n.y < 0.985) {
		slope_t = normalize(cross(vec3(0.0, 1.0, 0.0), n));
		slope_b = normalize(cross(n, slope_t));
		uv_y = vec2(dot(v_pos, slope_t), -dot(v_pos, slope_b)) * scale_top;
	} else {
		uv_y = v_pos.xz * scale_top;
	}
	float top_layer = float(layer_top);
	vec4 ay_top;
	vec4 py_top;
	if (varied_top) {
		vec2 uva;
		vec2 uvb;
		float t;
		tile_free(uv_y, uva, uvb, t);
		vec2 gx = dFdx(uv_y);
		vec2 gy = dFdy(uv_y);
		vec4 a0 = textureGrad(albedo_layers, vec3(uva, top_layer), gx, gy);
		vec4 a1 = textureGrad(albedo_layers, vec3(uvb, top_layer), gx, gy);
		float b = smoothstep(0.2, 0.8, t - 0.1 * dot(a0.rgb - a1.rgb, vec3(1.0)));
		ay_top = mix(a0, a1, b);
		py_top = mix(textureGrad(pack_layers, vec3(uva, top_layer), gx, gy), textureGrad(pack_layers, vec3(uvb, top_layer), gx, gy), b);
	} else {
		ay_top = texture(albedo_layers, vec3(uv_y, top_layer));
		py_top = texture(pack_layers, vec3(uv_y, top_layer));
	}
	vec4 ay_side = texture(albedo_layers, vec3(v_pos.xz * scale_side, float(layer_side)));
	vec4 py_side = texture(pack_layers, vec3(v_pos.xz * scale_side, float(layer_side)));

	// height-aware blend between top and side material on upward faces
	float hb = clamp(top_mask + (ay_top.a - ay_side.a) * 0.35 * top_mask * (1.0 - top_mask) * 4.0, 0.0, 1.0);
	vec3 col_top = tint_layer(ay_top.rgb, base, tint_top, luma_top);
	vec3 col_y_side = tint_layer(ay_side.rgb, base, tint_side, luma_side);
	vec3 col_y = mix(col_y_side, col_top, hb);
	vec4 pk_y = mix(py_side, py_top, hb);
	vec3 col_x = tint_layer(ax.rgb, base, tint_side, luma_side);
	vec3 col_z = tint_layer(az.rgb, base, tint_side, luma_side);

	vec3 albedo = col_x * w.x + col_y * w.y + col_z * w.z;
	vec4 pk = px * w.x + pk_y * w.y + pz * w.z;

	// whiteout-blended triplanar normal
	vec3 tnx = unpack_normal(px);
	vec3 tny = unpack_normal(pk_y);
	vec3 tnz = unpack_normal(pz);
	tnx = vec3(tnx.xy + n.zy, abs(tnx.z) * n.x);
	vec3 wn_y;
	if (slope_aligned_top && n.y < 0.985 && hb > 0.5) {
		wn_y = normalize(slope_t * tny.x + slope_b * -tny.y + n * tny.z);
	} else {
		tny = vec3(tny.xy + n.xz, abs(tny.z) * n.y);
		wn_y = tny.xzy;
	}
	tnz = vec3(tnz.xy + n.xy, abs(tnz.z) * n.z);
	vec3 wn = normalize(tnx.zyx * w.x + wn_y * w.y + tnz.xyz * w.z);

	// large-scale variation breaks up tiling
	vec3 mp = object_space ? v_pos * 3.0 : v_pos;
	float macro = texture(noise_tex, mp.xz * 0.011 + mp.y * 0.004).r * 0.65 + texture(noise_tex, mp.xz * 0.061).g * 0.35;
	albedo *= 1.0 + (macro - 0.5) * 2.0 * macro_strength;

	// a living lawn instead of one carpet: sun-dried straw patches, lush dark
	// clumps, bare earth where feet go, and wild flowers (white, yellow, violet)
	if (meadow && !object_space) {
		float up = top_mask * hb;
		vec2 q = v_pos.xz;
		float dry = smoothstep(0.52, 0.72, texture(noise_tex, q * 0.021 + vec2(0.37, 0.11)).g * 0.7 + texture(noise_tex, q * 0.09).b * 0.3);
		float lush = smoothstep(0.55, 0.75, texture(noise_tex, q * 0.033 + vec2(0.71, 0.53)).b);
		float bare = smoothstep(0.74, 0.86, texture(noise_tex, q * 0.047 + vec2(0.19, 0.83)).r) * smoothstep(0.45, 0.6, texture(noise_tex, q * 0.29).g);
		float l = dot(albedo, vec3(0.2126, 0.7152, 0.0722));
		albedo = mix(albedo, vec3(0.48, 0.44, 0.2) * clamp(l / 0.3, 0.6, 1.2) * 0.7, dry * 0.4 * up);
		albedo = mix(albedo, albedo * vec3(0.72, 0.86, 0.66), lush * 0.6 * up);
		albedo = mix(albedo, vec3(0.3, 0.23, 0.15), bare * 0.6 * up);
		// flowers: sparse dots, only where the grass is (not on the bare earth)
		vec2 cell = floor(q * 2.6);
		vec2 f = fract(q * 2.6) - 0.5;
		vec4 h = texture(noise_tex, cell * 0.0173 + 0.5);
		float bloom = step(0.9, h.r) * smoothstep(0.55, 0.7, texture(noise_tex, q * 0.012 + 0.23).r + 0.2) * (1.0 - bare);
		vec2 off = (h.gb - 0.5) * 0.5;
		float dot_ = 1.0 - smoothstep(0.07, 0.12, length(f - off));
		vec3 petal = h.a < 0.4 ? vec3(0.95, 0.93, 0.86) : (h.a < 0.75 ? vec3(0.98, 0.82, 0.22) : vec3(0.66, 0.46, 0.86));
		float fade = 1.0 - smoothstep(18.0, 40.0, length(VERTEX)); // tiny dots alias from afar
		albedo = mix(albedo, petal, dot_ * bloom * up * fade);
	}

	// dirt splash and damp near the ground on walls
	float rough = pk.b;
	float cavity = smoothstep(0.15, 0.88, pk.a);
	albedo *= mix(0.78, 1.04, cavity);
	if (grime > 0.0) {
		float g = (1.0 - smoothstep(0.0, 0.9, v_pos.y - ground_level)) * (1.0 - top_mask) * grime;
		g *= 0.6 + 0.4 * texture(noise_tex, v_pos.xz * 0.35 + v_pos.y * 0.2).b;
		albedo = mix(albedo, albedo * vec3(0.55, 0.5, 0.42), g);
		rough = mix(rough, 1.0, g * 0.5);
	}
	if (wetness > 0.0) {
		albedo *= 1.0 - wetness * 0.35;
		rough = mix(rough, 0.12, wetness);
	}

	ALBEDO = clamp(albedo, 0.0, 1.0);
	ROUGHNESS = clamp(rough * roughness_scale + roughness_offset, 0.03, 1.0);
	METALLIC = metallic_value;
	SPECULAR = clamp(specular_value + (1.0 - ROUGHNESS) * 0.12, 0.0, 1.0);
	AO = clamp(pk.a * mix(0.85, 1.0, cavity), 0.0, 1.0);
	AO_LIGHT_AFFECT = 0.52;
	vec3 view_n = object_space ? (VIEW_MATRIX * (MODEL_MATRIX * vec4(wn, 0.0))).xyz : (VIEW_MATRIX * vec4(wn, 0.0)).xyz;
	NORMAL = normalize(view_n);
#ifdef USE_SSS
	SSS_STRENGTH = sss_strength;
#endif
	if (emission_energy > 0.0) {
		EMISSION = emission_color * emission_energy;
	}
}
