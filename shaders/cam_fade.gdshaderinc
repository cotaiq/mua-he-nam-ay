// Follow-camera leaf fade (wave 4 camera fix). SceneRebuilder._cam_fade_globals
// sets these each tick: leaves within ~2.5 m of the camera, or inside a thin
// cylinder along the camera -> player-head line, are screen-door dithered
// away so the player stays visible through a crown. Only the main camera's
// pass fades (CAMERA_POSITION_WORLD must match cam_fade_eye), so shadow
// passes keep every leaf. cam_fade_on = 0 (pinned captures, overview) is off.
global uniform vec3 cam_fade_eye;
global uniform vec3 cam_fade_head;
global uniform float cam_fade_on;

float cam_fade_amount(vec3 p, vec3 cam) {
	if (cam_fade_on < 0.5 || distance(cam, cam_fade_eye) > 0.3) {
		return 0.0;
	}
	float near_f = 1.0 - smoothstep(1.4, 2.5, distance(p, cam_fade_eye));
	vec3 seg = cam_fade_head - cam_fade_eye;
	float t = dot(p - cam_fade_eye, seg) / max(dot(seg, seg), 1e-4);
	float r = distance(p, cam_fade_eye + seg * clamp(t, 0.0, 1.0));
	float line_f = (1.0 - smoothstep(0.55, 1.1, r)) * step(0.0, t) * (1.0 - smoothstep(0.85, 1.0, t));
	return max(near_f, line_f);
}

// true: drop this fragment (4x4 ordered dither against the fade amount)
bool cam_fade_discard(vec3 p, vec3 cam, vec2 frag) {
	float f = cam_fade_amount(p, cam);
	if (f <= 0.0) {
		return false;
	}
	ivec2 q = ivec2(frag) % 4;
	int i = q.x + q.y * 4;
	float b[16] = float[16](0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0, 3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0);
	return f > (b[i] + 0.5) / 16.0;
}
