shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded;
// Wispy apparition: fresnel rim, drifting noise holes and a fade toward the
// hem so the figure reads as mist rather than a solid body.
// `wraith` (game/GhostVisual.gd meshes): the robe / sleeves / orb / tail
// of the combat ghosts. Their vertex COLOR carries r = body (1) -> tattered
// end (0), g = how much the part sways like cloth, and UV runs around / along
// the part, so the hem frays into wisps and waves while the shoulders stay put.

uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform vec3 tint : source_color = vec3(0.62, 0.74, 0.92);
uniform float strength = 0.55;
// Combat feedback (per-enemy material copies): hit flash to white and a
// noise-threshold dissolve on death. Both 0 = the plain apparition.
uniform float flash : hint_range(0.0, 1.0) = 0.0;
uniform float dissolve : hint_range(0.0, 1.0) = 0.0;
uniform bool wraith = false;
uniform vec3 core_tint : source_color = vec3(0.35, 0.45, 0.6);
uniform float core = 0.18;
uniform float rim_gain = 1.3;
uniform float rim_power = 1.8;
uniform float wave = 1.0;
uniform float phase = 0.0;

varying vec3 v_obj;
varying vec4 v_col;

void vertex() {
	v_obj = VERTEX;
	v_col = COLOR;
	if (wraith) {
		float w = COLOR.g * wave;
		float ph = TIME * 1.1 + phase;
		vec3 off;
		off.x = sin(ph * 1.3 + VERTEX.y * 3.1 + VERTEX.z * 2.0) * 0.07 + sin(ph * 2.9 + VERTEX.y * 7.0 + VERTEX.x * 4.0) * 0.03;
		off.z = cos(ph * 1.1 + VERTEX.y * 2.7 + VERTEX.x * 2.5) * 0.08 - 0.04;
		off.y = sin(ph * 1.7 + VERTEX.x * 5.0 + VERTEX.z * 5.0) * 0.03;
		VERTEX += off * w;
		VERTEX.xz *= 1.0 + w * (0.08 + 0.05 * sin(ph * 2.3 + VERTEX.y * 4.0));
	} else {
		VERTEX.x += sin(TIME * 1.7 + VERTEX.y * 5.0) * 0.03 * (1.0 - VERTEX.y);
	}
}

void fragment() {
	float rim = pow(1.0 - abs(dot(NORMAL, VIEW)), wraith ? rim_power : 2.2);
	float hem;
	vec3 col;
	if (wraith) {
		// mist drifting up the body, holes that open and close
		float n1 = texture(noise_tex, vec2(UV.x * 3.0, UV.y * 1.2 - TIME * 0.12 + phase)).r;
		float n2 = texture(noise_tex, vec2(UV.x * 5.0 + TIME * 0.03, UV.y * 2.5 - TIME * 0.2)).g;
		float mist = 0.45 + 1.1 * n1 * n2;
		// the tattered end: the body fade eaten away by coarse noise
		float tat = texture(noise_tex, vec2(UV.x * 4.0 + phase, UV.y * 0.8 - TIME * 0.05)).b;
		hem = clamp(v_col.r * 1.5 - (1.0 - tat) * 0.7, 0.0, 1.0);
		float flick = 0.86 + 0.14 * sin(TIME * 7.3 + phase * 3.0) * sin(TIME * 2.1 + phase);
		float a = (rim * rim_gain + core) * mist * hem * strength * flick;
		col = mix(core_tint, tint, clamp(rim * 1.6, 0.0, 1.0)) * a;
	} else {
		float n = texture(noise_tex, v_obj.xy * 0.9 + vec2(0.0, TIME * 0.08)).r;
		n *= texture(noise_tex, v_obj.zy * 1.7 - vec2(TIME * 0.05, TIME * 0.11)).g * 1.6;
		hem = smoothstep(-0.6, 0.4, v_obj.y);
		float a = (rim * 0.9 + 0.12) * smoothstep(0.25, 0.75, n) * hem * strength;
		col = tint * a;
	}
	if (dissolve > 0.0) {
		float d = texture(noise_tex, v_obj.xy * 2.3 + v_obj.zx * 1.1).r;
		float t = dissolve * 1.15;
		if (d < t) {
			discard;
		}
		float edge = 1.0 - smoothstep(t, t + 0.12, d);
		col = col * (1.0 - dissolve) + vec3(0.7, 0.9, 1.0) * edge * 0.9 * hem;
	}
	col = mix(col, vec3(1.0) * (rim * 0.9 + 0.3) * hem, flash * 0.85);
	ALBEDO = col;
}
