shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;
// Grass blade clumps. COLOR.r = height along the blade (0 root, 1 tip),
// COLOR.g = per-blade tint seed, COLOR.b = stiffness.

uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform vec3 root_color : source_color = vec3(0.15, 0.22, 0.07);
uniform vec3 tip_color : source_color = vec3(0.42, 0.58, 0.15);
uniform vec3 dry_color : source_color = vec3(0.55, 0.5, 0.3);
uniform float fade_start = 34.0;
uniform float fade_end = 52.0;
uniform vec3 player_pos = vec3(0.0, -100.0, 0.0);
#include "res://shaders/skill_force.gdshaderinc"

varying float v_h;
varying float v_tint;
varying float v_dry;
varying float v_gust;

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 origin = MODEL_MATRIX[3].xyz;
	float h = COLOR.r;
	float dist = length(origin - CAMERA_POSITION_WORLD);
	float fade = 1.0 - smoothstep(fade_start, fade_end, dist);
	// shrink blades into the ground before the chunk is culled
	VERTEX.y *= fade;
	float gust = texture(noise_tex, wp.xz * 0.012 + TIME * vec2(0.03, 0.018)).r;
	float wave = sin(TIME * 2.2 + wp.x * 0.35 + wp.z * 0.2);
	vec3 bend = vec3(0.12 + wave * 0.1, 0.0, 0.06 + cos(TIME * 1.7 + wp.z * 0.3) * 0.06) * (0.3 + gust * 1.4);
	// trampled by the player
	vec3 away = wp - player_pos;
	float push = (1.0 - smoothstep(0.2, 0.9, length(away.xz))) * step(abs(away.y), 1.5);
	bend.xz += normalize(away.xz + vec2(0.001)) * push * 0.5;
	// flattened by a technique's shock wave (SkillForces), springing back as it fades
	vec2 blast = skill_force(wp.xz).xy;
	float bl = length(blast);
	bend.xz += bl > 1.4 ? blast * (1.4 / bl) : blast;
	bend *= h * h * (1.0 - COLOR.b * 0.5);
	vec3 world = wp + bend;
	world.y -= length(bend) * 0.4 * h;
	VERTEX = (inverse(MODEL_MATRIX) * vec4(world, 1.0)).xyz;
	v_h = h;
	v_tint = COLOR.g;
	v_dry = texture(noise_tex, origin.xz * 0.02).g;
	v_gust = gust;
	// soft, mostly upward normals so fields shade like a surface
	NORMAL = normalize(mix(NORMAL, inverse(mat3(MODEL_MATRIX)) * vec3(0.0, 1.0, 0.0), 0.65));
}

void fragment() {
	vec3 col = mix(root_color, tip_color, smoothstep(0.0, 1.0, v_h));
	col *= 0.78 + v_tint * 0.45;
	float dry = smoothstep(0.7, 0.85, v_dry) * 0.45 + step(0.96, v_tint) * 0.4;
	col = mix(col, dry_color * mix(0.6, 1.0, v_h), clamp(dry, 0.0, 0.8));
	// wind wave sheen across the meadow tips
	col *= 1.0 + (v_gust - 0.5) * 0.18 * v_h;
	ALBEDO = col;
	ROUGHNESS = mix(0.78, 0.48, v_h * (0.5 + 0.5 * v_gust));
	SPECULAR = mix(0.25, 0.46, v_h);
	BACKLIGHT = col * vec3(1.15, 1.25, 0.75) * 0.82 * v_h;
	AO = mix(0.26, 1.0, v_h);
	AO_LIGHT_AFFECT = 0.65;
}
