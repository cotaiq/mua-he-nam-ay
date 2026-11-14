// shaders/water_bed.gdshader — the bed under the village water
// (game/world/WaterBed.gd): wet sand, gravel bars along the banks and in the
// shallows, silt where the water is wide and still, a little green algae.
// Vertex colour: r gravel, g silt, b depth (0..1.5 m). UV is world x / z.
// The water above does the reflection, the absorption and the caustics.
shader_type spatial;
render_mode cull_disabled;

uniform sampler2D sand_alb : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D sand_nrm : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D gravel_alb : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D gravel_nrm : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D mud_alb : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D mud_nrm : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform float sand_tile = 0.45; // repeats per metre
uniform float gravel_tile = 0.8;
uniform float mud_tile = 0.35;
uniform vec3 sand_tint : source_color = vec3(0.8, 0.73, 0.58);
uniform vec3 silt_tint : source_color = vec3(0.42, 0.38, 0.27);
uniform vec3 algae : source_color = vec3(0.32, 0.4, 0.2);

varying vec4 v_col;

void vertex() {
	v_col = COLOR;
}

void fragment() {
	vec2 p = UV;
	float n1 = texture(noise_tex, p * 0.07).r;
	float n2 = texture(noise_tex, p * 0.23 + 0.37).g;
	float n3 = texture(noise_tex, p * 0.031).b;
	// gravel bars break up along the banks; silt patches in the still middle
	float gw = smoothstep(0.38, 0.62, v_col.r + (n1 - 0.5) * 0.7 + (n2 - 0.5) * 0.25);
	float mw = smoothstep(0.35, 0.7, v_col.g + (n3 - 0.5) * 0.6) * (1.0 - gw);
	vec3 sand = texture(sand_alb, p * sand_tile).rgb;
	float sl = dot(sand, vec3(0.2126, 0.7152, 0.0722));
	sand = mix(sand, sand_tint * sl / 0.5, 0.4);
	vec3 gravel = texture(gravel_alb, p * gravel_tile).rgb;
	vec3 mud = texture(mud_alb, p * mud_tile).rgb;
	mud = mix(mud, silt_tint * dot(mud, vec3(0.333)) / 0.35, 0.5);
	vec3 col = mix(sand, gravel, gw);
	col = mix(col, mud, mw);
	// algae film in the deeper, slower parts; everything wet and darker
	float alg = smoothstep(0.45, 0.8, n2 * 0.6 + n3 * 0.6) * smoothstep(0.15, 0.6, v_col.b) * 0.55;
	col = mix(col, col * algae / 0.33, alg);
	col *= 1.05 * (0.9 + 0.2 * n1);
	ALBEDO = col;
	vec3 nm = mix(texture(sand_nrm, p * sand_tile).rgb, texture(gravel_nrm, p * gravel_tile).rgb, gw);
	nm = mix(nm, texture(mud_nrm, p * mud_tile).rgb, mw);
	NORMAL_MAP = nm;
	NORMAL_MAP_DEPTH = 1.0 + gw * 0.6;
	// the water above does the shine; the bed itself is matt under it
	ROUGHNESS = mix(0.78, 0.92, gw);
	SPECULAR = 0.2;
}
