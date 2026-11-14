shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;
// game/world/ValleyClouds.gd: clouds and mist. Each instance of the
// MultiMesh is one puff: a camera-facing card (instance basis x/y lengths
// are its width and height in metres) filled with a noise-eroded soft ball,
// lit as a sphere by the sun (bright crown, blue-grey belly, a silver rim
// against the light). It melts into whatever is behind it (depth fade), fades
// out as the camera comes close or goes inside, and drifts downwind along a
// loop of `drift_len` metres, fading in and out at the ends of the loop.
//
// INSTANCE_CUSTOM: r = seed 0..1, g = opacity, b = drift phase 0..1,
// a = kind (0 high cloud, 1 low band, 2 slope mist, 3 water mist).

global uniform vec3 wind_state;

uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D depth_tex : hint_depth_texture, filter_linear_mipmap;
uniform vec3 sun_dir = vec3(0.3, 0.8, 0.2); // towards the sun, world space
uniform vec3 sun_col : source_color = vec3(1.0, 0.97, 0.92);
uniform vec3 shade_col : source_color = vec3(0.56, 0.62, 0.72);
uniform float brightness = 1.0;
uniform float density = 1.0; // the time of day and the kind (set per MultiMesh)
uniform float drift_len = 400.0;
uniform float drift_speed = 2.0;
uniform float soft_depth = 30.0; // metres of depth fade against the ground
uniform float near_fade = 1.0; // x the puff size: closer than this, it fades out

varying vec3 v_center;
varying vec2 v_size;
varying vec4 v_custom;
varying float v_drift_fade;

void vertex() {
	vec3 c = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	vec2 size = vec2(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz));
	vec4 cu = INSTANCE_CUSTOM;
	// drift downwind round a loop, fading at its ends
	vec2 wd = normalize(wind_state.xy + vec2(0.0001));
	float gust = 0.6 + wind_state.z;
	float s = fract(cu.b + TIME * drift_speed * gust / max(drift_len, 1.0));
	c.xz += wd * (s - 0.5) * drift_len;
	v_drift_fade = smoothstep(0.0, 0.15, s) * smoothstep(1.0, 0.85, s);
	// the card faces the camera, upright
	vec3 to_cam = CAMERA_POSITION_WORLD - c;
	vec3 fwd = normalize(vec3(to_cam.x, 0.0, to_cam.z) + vec3(0.0001, 0.0, 0.0));
	vec3 right = normalize(cross(vec3(0.0, 1.0, 0.0), fwd));
	vec3 up = normalize(cross(fwd, right));
	// seen from above, lay the card over towards the view so it keeps its area
	vec3 view_dir = normalize(to_cam);
	up = normalize(mix(up, cross(right, view_dir) * -1.0, clamp(abs(view_dir.y) * 0.9, 0.0, 0.9)));
	vec3 wp = c + right * VERTEX.x * size.x + up * VERTEX.y * size.y;
	v_center = c;
	v_size = size;
	v_custom = cu;
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(wp, 1.0);
}

float fbm(vec2 p) {
	float n = texture(noise_tex, p).r * 0.5;
	n += texture(noise_tex, p * 2.03 + vec2(0.17, 0.31)).g * 0.27;
	n += texture(noise_tex, p * 4.1 + vec2(0.53, 0.11)).b * 0.15;
	n += texture(noise_tex, p * 8.3 + vec2(0.29, 0.77)).a * 0.08;
	return n;
}

void fragment() {
	vec2 q = UV * 2.0 - 1.0; // -1..1, +y up
	q.y = -q.y;
	float seed = v_custom.r;
	float kind = v_custom.a;
	// a cluster of three lobes (placed by the seed), eroded at the edge by
	// noise that slowly boils, so no two puffs share an outline
	float t = TIME * 0.004;
	vec2 np = q * vec2(0.35, 0.3) + vec2(seed * 7.3, seed * 3.1) + vec2(t, -t * 0.6);
	float n = fbm(np);
	float n_fine = fbm(np * 2.7 + 0.5);
	float flat_base = kind > 1.5 ? 0.6 : 0.25; // mist lies flatter
	vec2 qq = q;
	qq.y = q.y < 0.0 ? q.y * (1.0 + flat_base * 1.4) : q.y;
	vec2 l1 = vec2(fract(seed * 13.7) - 0.5, fract(seed * 7.1) * 0.3) * 0.9;
	vec2 l2 = vec2(fract(seed * 5.3) - 0.5, fract(seed * 11.9) * 0.35 - 0.1) * 0.9;
	float r = min(length(qq) * 1.05, min(length(qq - l1) * 1.45, length(qq - l2) * 1.6));
	float body = 1.0 - smoothstep(0.15, 1.0, r + (n - 0.5) * 1.2 + (n_fine - 0.5) * 0.45);
	body = clamp(body * 1.5, 0.0, 1.0);
	// wisps and holes where it is thin
	body *= smoothstep(0.08, 0.45, body + (n_fine - 0.5) * 0.6);
	float alpha = body * v_custom.g * density * v_drift_fade;
	// mist seen from above is a thin veil, not a sheet
	vec3 vdir = normalize(CAMERA_POSITION_WORLD - v_center);
	alpha *= kind > 1.5 ? mix(1.0, 0.45, abs(vdir.y)) : 1.0;
	// melt into the ground behind
	float depth = textureLod(depth_tex, SCREEN_UV, 0.0).r;
	vec4 vp = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	float scene_z = -vp.z / vp.w;
	vec4 mp = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, FRAGCOORD.z, 1.0);
	float my_z = -mp.z / mp.w;
	alpha *= smoothstep(0.0, soft_depth, scene_z - my_z);
	// close to the camera the card would show: fade it away
	float cam_d = length(CAMERA_POSITION_WORLD - v_center);
	float rad = max(v_size.x, v_size.y);
	alpha *= smoothstep(rad * 0.35 * near_fade, rad * 1.1 * near_fade, cam_d);
	if (alpha < 0.004) {
		discard;
	}
	// light it as a ball: a normal from the card position and the noise
	vec3 nv = normalize(vec3(q.x, q.y, sqrt(max(1.0 - dot(q, q) * 0.6, 0.05)) + (n - 0.5)));
	vec3 sun_v = normalize((VIEW_MATRIX * vec4(sun_dir, 0.0)).xyz);
	float lambert = clamp(dot(nv, sun_v) * 0.5 + 0.5, 0.0, 1.0);
	float thick = body * (0.6 + 0.4 * n);
	float lit = mix(lambert, 1.0, 0.25) * mix(1.0, 0.7, thick * 0.6);
	// the crown catches the light, the belly is the colour of the sky beneath
	lit *= mix(0.78, 1.08, smoothstep(-0.8, 0.9, q.y));
	vec3 col = mix(shade_col, sun_col, lit);
	// a silver edge where the sun is behind the cloud
	float behind = clamp(-sun_v.z, 0.0, 1.0);
	col += sun_col * pow(1.0 - body, 2.0) * behind * 0.5;
	ALBEDO = col * brightness;
	ALPHA = clamp(alpha, 0.0, 1.0);
}
