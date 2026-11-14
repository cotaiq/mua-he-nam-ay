shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx, depth_draw_opaque;
// Jungle plants around Hang Dơi (game/mountain/CaveJungle.gd): the vine
// curtain over the mouth, creepers on the rock, lianas, elephant-ear
// (alocasia / colocasia) leaves and ferns. Leaves are real polygons (no
// alpha cut), so they stay crisp close up.
//  COLOR.rgb  tint, COLOR.a  ambient occlusion (0 deep inside .. 1 outer)
//  UV         leaf blade coordinates: x across (-1 .. 1), y base .. tip
//             (0 .. 1); stems and vine cords have UV.y = -1
//  UV2.x      sway weight in metres (how far below its anchor a vine point
//             hangs, or how high above its root a leaf sits), UV2.y a phase
// The vertex shader swings vines like cords in the wind (more the lower
// they hang), flutters leaf tips, and (push_radius > 0) parts the vines
// around the player walking through them. Leaves near the follow camera
// fade out like the tree crowns (cam_fade.gdshaderinc).

uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform float sway = 0.03; // m of swing per m^1.5 of hang
uniform vec3 sway_axis_a = vec3(1.0, 0.0, 0.0);
uniform vec3 sway_axis_b = vec3(0.0, 0.0, 1.0);
uniform float flutter = 0.012;
uniform float push_radius = 0.0;
uniform float gloss = 0.3; // 0 matte .. 1 waxy
uniform float veins = 0.0; // pale midrib and side veins on the blades
uniform float translucency = 0.5;
uniform float wind = 1.0;

#include "res://shaders/cam_fade.gdshaderinc"

varying vec3 v_world;

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float hang = max(UV2.x, 0.0);
	float ph = UV2.y;
	float gust = texture(noise_tex, wp.xz * 0.02 + TIME * vec2(0.021, 0.013)).r;
	float k = sway * pow(hang, 1.5) * wind;
	vec3 off = sway_axis_a * sin(TIME * 1.05 + ph * 6.283 + wp.y * 0.3) * (0.45 + gust) * k;
	off += sway_axis_b * sin(TIME * 0.77 + ph * 4.1 + wp.y * 0.22) * (0.3 + gust * 0.8) * k * 0.7;
	if (UV.y >= 0.0) {
		float f = sin(TIME * 5.3 + ph * 21.0 + (wp.x + wp.z) * 7.0) * flutter * UV.y * (0.5 + gust) * wind;
		off += vec3(f * 0.6, f, -f * 0.4);
	}
	// the player walking through the curtain parts it
	if (push_radius > 0.0 && cam_fade_on > 0.5) {
		vec2 d = wp.xz - cam_fade_head.xz;
		float dist = length(d);
		float band = smoothstep(cam_fade_head.y - 1.9, cam_fade_head.y - 1.2, wp.y) * (1.0 - smoothstep(cam_fade_head.y + 0.2, cam_fade_head.y + 0.7, wp.y));
		if (dist < push_radius && band > 0.0) {
			off.xz += d / max(dist, 0.001) * (push_radius - dist) * band * clamp(hang * 0.8, 0.0, 1.0);
		}
	}
	VERTEX += inverse(mat3(MODEL_MATRIX)) * off;
	v_world = wp + off;
}

void fragment() {
	if (cam_fade_discard(v_world, CAMERA_POSITION_WORLD, FRAGCOORD.xy)) {
		discard;
	}
	vec3 col = pow(COLOR.rgb, vec3(2.2));
	float var = texture(noise_tex, v_world.xz * 0.37 + v_world.y * 0.21).g;
	col *= 0.86 + 0.28 * var;
	float stem = step(UV.y, -0.5);
	if (veins > 0.0 && stem < 0.5) {
		float ax = abs(UV.x);
		float mid = 1.0 - smoothstep(0.015, 0.045, ax);
		float side = 1.0 - smoothstep(0.0, 0.07, abs(fract(UV.y * 7.0 - ax * 2.2) - 0.5) - 0.43);
		side *= smoothstep(0.06, 0.15, ax) * (1.0 - smoothstep(0.8, 0.98, ax));
		float edge = smoothstep(0.82, 1.0, ax);
		col = mix(col, col * vec3(1.35, 1.4, 1.1) + vec3(0.02, 0.03, 0.0), max(mid, side * 0.55) * veins);
		col *= 1.0 - edge * 0.18;
	}
	if (!FRONT_FACING) {
		col *= 0.9; // (NORMAL is already flipped for back faces: cull_disabled)
	}
	ALBEDO = col;
	ROUGHNESS = mix(0.75, 0.48, gloss * (1.0 - stem));
	SPECULAR = mix(0.22, 0.4, gloss);
	AO = mix(0.35, 1.0, COLOR.a);
	AO_LIGHT_AFFECT = 0.45;
	BACKLIGHT = col * translucency * (1.0 - stem * 0.8);
}
