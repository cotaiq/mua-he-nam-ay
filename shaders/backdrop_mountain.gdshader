shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;
// game/world/Backdrop.gd: the far ranges round the world. Forest canopy over
// the slopes (dark and light stands, lumpy with crowns), rock and scree on the
// steep faces and the crests, a little grass on the high saddles, and haze
// with distance so range after range fades towards the sky.

uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform vec3 forest_dark : source_color = vec3(0.05, 0.12, 0.045);
uniform vec3 forest_light : source_color = vec3(0.15, 0.27, 0.09);
uniform vec3 meadow : source_color = vec3(0.36, 0.44, 0.2);
uniform vec3 rock_a : source_color = vec3(0.5, 0.46, 0.4);
uniform vec3 rock_b : source_color = vec3(0.38, 0.37, 0.35);
uniform vec3 haze : source_color = vec3(0.6, 0.69, 0.8);
uniform float haze_k = 0.00009;

varying vec3 v_world;
varying vec3 v_n;

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_n = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 p = v_world;
	vec3 n = normalize(v_n);
	if (n.y < 0.0) {
		n = -n;
	}
	float n1 = texture(noise_tex, p.xz * 0.0021).r;
	float n2 = texture(noise_tex, p.xz * 0.013 + 0.37).g;
	float n3 = texture(noise_tex, p.xz * 0.00045 + 0.11).b;
	float slope = 1.0 - n.y;
	// forest: stands of darker and lighter species, crowns as fine lumps
	float crowns = texture(noise_tex, p.xz * 0.05).r * 0.6 + n2 * 0.4;
	vec3 forest = mix(forest_dark, forest_light, smoothstep(0.25, 0.8, n1 * 0.7 + crowns * 0.3));
	forest *= 0.8 + 0.35 * crowns;
	// rock where it is too steep for trees and along the high crests
	float rock = smoothstep(0.38, 0.55, slope + (n2 - 0.5) * 0.18) * smoothstep(120.0, 380.0, p.y);
	rock = max(rock, smoothstep(1150.0, 1450.0, p.y + (n1 - 0.5) * 300.0) * smoothstep(0.12, 0.3, slope));
	vec3 stone = mix(rock_a, rock_b, n3) * (0.85 + 0.3 * n2);
	// streaks down the faces
	stone *= 0.85 + 0.2 * texture(noise_tex, vec2(p.x * 0.004 + p.z * 0.004, p.y * 0.0008)).r;
	// open grass on the gentle high ground
	float open_g = smoothstep(0.55, 0.75, n3) * smoothstep(0.2, 0.05, slope) * smoothstep(500.0, 900.0, p.y);
	vec3 col = mix(forest, meadow, open_g * 0.7);
	col = mix(col, stone, rock);
	// haze: far ranges lose their colour and contrast towards the sky
	float d = length(CAMERA_POSITION_WORLD - p);
	float hz = 1.0 - exp(-d * haze_k);
	col = mix(col, haze * 0.45, hz * 0.4);
	ALBEDO = col;
	ROUGHNESS = mix(0.85, 0.75, rock);
	SPECULAR = 0.25;
	// the bumps of the canopy and the rock read in the light
	vec2 g = vec2(texture(noise_tex, p.xz * 0.05 + vec2(0.01, 0.0)).r - texture(noise_tex, p.xz * 0.05 - vec2(0.01, 0.0)).r,
		texture(noise_tex, p.xz * 0.05 + vec2(0.0, 0.01)).r - texture(noise_tex, p.xz * 0.05 - vec2(0.0, 0.01)).r);
	vec3 wn = normalize(n + vec3(-g.x, 0.0, -g.y) * 2.5 * (1.0 - hz));
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
}
