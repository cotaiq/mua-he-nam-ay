shader_type spatial;
// Quạt Ba Tiêu: one gust of the fan. A strip mesh, one strip per streak
// (COLOR = its random seed, UV.x 0 tail .. 1 head along it, UV.y across).
// Most streaks race out in the fan's cone (local -Z forward), waving and
// lifting a little; a few are curls (anime wind commas) that roll forward.
// Camera-facing ribbons, white with a faint leaf tint, fading as the gust
// dies.
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform float age = 0.0;
uniform float life = 0.8;
uniform float reach = 6.0;
uniform float half_angle = 0.6;
uniform float power = 1.0;
uniform vec3 light_col = vec3(1.0);

varying float v_s;
varying float v_a;

vec3 streak_point(float x, vec4 sd) {
	x = max(x, 0.0);
	float yaw = (sd.r * 2.0 - 1.0) * half_angle * 0.95;
	float pitch = (sd.g - 0.35) * 0.32;
	vec3 fwd = vec3(sin(yaw) * cos(pitch), sin(pitch), -cos(yaw) * cos(pitch));
	vec3 side = normalize(cross(fwd, vec3(0.0, 1.0, 0.0)));
	vec3 up = cross(side, fwd);
	float k = x / reach;
	vec3 p = fwd * x;
	p += side * sin(x * 1.7 + sd.b * 6.28) * 0.14 * (0.25 + k);
	p += up * (k * k * 0.5 * sd.a + sin(x * 1.1 + sd.r * 9.0) * 0.06);
	return p;
}

vec3 curl_point(float s, vec4 sd, float head) {
	float yaw = (sd.r * 2.0 - 1.0) * half_angle * 0.7;
	vec3 fwd = vec3(sin(yaw), 0.0, -cos(yaw));
	vec3 side = normalize(cross(fwd, vec3(0.0, 1.0, 0.0)));
	float th = s * 6.283 * 0.55 + sd.b * 6.28 - age * 3.0;
	float r = (0.3 + 0.35 * sd.a) * (1.0 - 0.5 * s) * (0.5 + 0.5 * head / reach);
	vec3 c = fwd * head + vec3(0.0, 0.15 + 0.6 * sd.g, 0.0);
	return c + (side * cos(th) + vec3(0.0, 1.0, 0.0) * sin(th)) * r - fwd * s * 0.25;
}

void vertex() {
	vec4 sd = COLOR;
	float s = UV.x;
	bool curl = sd.g > 0.95; // one or two open hooks, not a row of coils
	float delay = sd.a * 0.12;
	float t = clamp((age - delay) / (0.42 + 0.2 * sd.b), 0.0, 1.0);
	float ease = 1.0 - (1.0 - t) * (1.0 - t);
	float head = reach * (0.65 + 0.4 * sd.b) * ease;
	vec3 p0;
	vec3 p1;
	if (curl) {
		p0 = curl_point(s, sd, head * 0.8);
		p1 = curl_point(s + 0.02, sd, head * 0.8);
		v_a = 1.0;
	} else {
		float len = 0.9 + sd.b * 1.7;
		float x = head - len * (1.0 - s);
		p0 = streak_point(x, sd);
		p1 = streak_point(x + 0.05, sd);
		v_a = smoothstep(0.0, 0.3, x);
	}
	vec3 cam = (inverse(MODELVIEW_MATRIX) * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	vec3 across = cross(normalize(p1 - p0 + vec3(1e-5)), cam - p0);
	if (length(across) < 1e-5) across = vec3(0.0, 1.0, 0.0);
	float w = (0.028 + 0.05 * sd.a) * (curl ? 1.3 : 1.0) * (0.4 + 0.6 * s) * (0.8 + 0.3 * power);
	VERTEX = p0 + normalize(across) * (UV.y - 0.5) * w;
	v_s = s;
}

void fragment() {
	float edge = pow(max(0.0, sin(UV.y * 3.14159)), 1.3);
	float fade = (1.0 - smoothstep(life * 0.55, life, age)) * smoothstep(0.0, 0.05, age);
	float a = edge * pow(v_s, 0.7) * v_a * fade * 0.85;
	vec3 c = mix(vec3(0.82, 0.95, 0.8), vec3(1.0), v_s);
	ALBEDO = c * light_col;
	ALPHA = clamp(a, 0.0, 1.0);
}
