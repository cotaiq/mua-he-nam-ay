shader_type spatial;
render_mode blend_mix, depth_draw_always, cull_disabled, unshaded, shadows_disabled;
// depth_draw_always + render_priority (face 1, hair 2): the face hides the
// hair behind it and the hair in front still draws over the face.
// The parts of a combat ghost (game/GhostVisual.gd) that must read darker
// than the scene, which an additive shader can't do: mode 0 = the pale face
// with hollow eye sockets and gaping mouth (and the thin drooping hands),
// mode 1 = the long black hair hanging over it. Same vertex COLOR / UV
// convention as realism_ghost.gdshader's wraith mode (r = body -> frayed
// end, g = sway), and the same flash / dissolve uniforms.

uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform int mode = 0;
uniform vec3 albedo : source_color = vec3(0.8, 0.84, 0.88);
uniform float alpha = 0.9;
uniform vec3 head_centre = vec3(0.0, 1.53, 0.02);
uniform vec3 head_radius = vec3(0.12, 0.155, 0.13);
uniform vec3 eye_glow : source_color = vec3(0.45, 0.75, 1.0);
uniform float eye_glow_gain = 0.6;
uniform float brow_y = 1.56;
uniform float wave = 1.0;
uniform float phase = 0.0;
uniform float flash : hint_range(0.0, 1.0) = 0.0;
uniform float dissolve : hint_range(0.0, 1.0) = 0.0;

varying vec3 v_obj;
varying vec4 v_col;

void vertex() {
	v_obj = VERTEX;
	v_col = COLOR;
	float w = COLOR.g * wave;
	float ph = TIME * 1.1 + phase;
	VERTEX.x += (sin(ph * 1.3 + VERTEX.y * 3.1 + VERTEX.z * 2.0) * 0.06 + sin(ph * 2.9 + VERTEX.y * 7.0) * 0.02) * w;
	VERTEX.z += (cos(ph * 1.1 + VERTEX.y * 2.7 + VERTEX.x * 2.5) * 0.06 - 0.03) * w;
}

void fragment() {
	float rim = pow(1.0 - abs(dot(NORMAL, VIEW)), 1.6);
	float flick = 0.9 + 0.1 * sin(TIME * 6.1 + phase * 2.0) * sin(TIME * 1.7 + phase);
	float tat = texture(noise_tex, vec2(UV.x * 4.0 + phase, UV.y * 0.8 - TIME * 0.04)).b;
	float body = clamp(v_col.r * 1.5 - (1.0 - tat) * 0.7, 0.0, 1.0);
	vec3 col = albedo;
	float a = alpha * body;
	if (mode == 0) {
		vec3 p = (v_obj - head_centre) / head_radius;
		float front = step(0.0, p.z);
		float le = length((p.xy - vec2(-0.36, 0.1)) * vec2(1.0, 0.8));
		float re = length((p.xy - vec2(0.36, 0.1)) * vec2(1.0, 0.8));
		float eye = min(le, re);
		float socket = (1.0 - smoothstep(0.12, 0.3, eye)) * front;
		float mouth = (1.0 - smoothstep(0.1, 0.24, length((p.xy - vec2(0.0, -0.45)) * vec2(1.7, 0.85)))) * front;
		float cheek = (1.0 - smoothstep(0.2, 0.5, length(p.xy - vec2(0.0, -0.15)))) * front * 0.15;
		col = mix(col, col * 0.55, cheek + rim * 0.5);
		col = mix(col, vec3(0.02, 0.02, 0.03), max(socket, mouth * 0.9));
		col += eye_glow * (1.0 - smoothstep(0.0, 0.07, eye)) * front * eye_glow_gain;
		a *= 1.0 - rim * 0.55;
	} else {
		// strands: stretched noise across the hair, sparse over the face
		float s = texture(noise_tex, vec2(UV.x * 18.0, UV.y * 0.12 + phase)).r;
		float s2 = texture(noise_tex, vec2(UV.x * 41.0 + 0.3, UV.y * 0.2)).g;
		float strands = smoothstep(0.3, 0.55, s * 0.6 + s2 * 0.6);
		vec2 dir = normalize(v_obj.xz - head_centre.xz + vec2(0.0001));
		float face_side = smoothstep(0.45, 0.8, dir.y) * step(v_obj.y, brow_y);
		float sparse = smoothstep(0.62, 0.72, s * 0.5 + s2 * 0.7);
		a *= mix(mix(0.55, 1.0, strands), sparse * 0.9, face_side);
		col = mix(albedo, albedo + vec3(0.1, 0.12, 0.16), rim * strands);
	}
	a *= flick;
	if (dissolve > 0.0) {
		float d = texture(noise_tex, v_obj.xy * 2.3 + v_obj.zx * 1.1).r;
		float t = dissolve * 1.15;
		if (d < t) {
			discard;
		}
		float edge = 1.0 - smoothstep(t, t + 0.12, d);
		col = mix(col, vec3(0.7, 0.9, 1.0), edge);
		a *= 1.0 - dissolve * 0.5;
	}
	col = mix(col, vec3(1.0), flash * 0.8);
	if (a < 0.03) {
		discard; // nothing visible: no depth write either
	}
	ALBEDO = col;
	ALPHA = clamp(a, 0.0, 1.0);
}
