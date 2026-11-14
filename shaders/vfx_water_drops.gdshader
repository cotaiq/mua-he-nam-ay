shader_type spatial;
// Ballistic water droplets for Cau Nuoc (shed off the stream, the splash crown
// at the end of the jet, bursts on a hit enemy). One MultiMesh instance per
// droplet: the instance origin is where it is born, INSTANCE_CUSTOM =
// (birth time, life, size, seed). The velocity is derived from the seed and the
// uniforms, so a cast only has to write the instance buffer once. Drawn as
// small capsules stretched along their velocity, so they read as streaks.
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;

#include "res://shaders/vfx_noise.gdshaderinc"

uniform float age = 0.0;
uniform vec3 jet_dir = vec3(0.0, 0.0, -1.0); // horizontal direction of the jet (world)
uniform float emit_mode = 0.0;       // 0 shed from the stream, 1 splash crown
uniform float speed = 3.0;
uniform float up_speed = 1.5;
uniform float ground_y = -1000.0;
uniform vec3 light_col = vec3(1.0);
uniform float intensity = 1.0;
uniform float gravity_y = -9.8;

varying float v_alpha;
varying float v_glint;

void vertex() {
	float birth = INSTANCE_CUSTOM.x;
	float life = max(INSTANCE_CUSTOM.y, 0.01);
	float size = INSTANCE_CUSTOM.z;
	float seed = INSTANCE_CUSTOM.w;
	float tau = age - birth;
	float h1 = vfx_hash11(seed + 1.7);
	float h2 = vfx_hash11(seed + 5.3);
	float h3 = vfx_hash11(seed + 9.1);
	float ph = h2 * 6.2831853;
	vec3 side = normalize(cross(jet_dir, vec3(0.0, 1.0, 0.0)) + vec3(0.0001));
	vec3 vel;
	if (emit_mode < 0.5) {
		// shed sideways and up off the stream, still carrying its forward motion
		vec3 lat = side * cos(ph) + vec3(0.0, 1.0, 0.0) * sin(ph);
		vel = jet_dir * speed * (0.25 + 0.5 * h1) + lat * speed * (0.25 + 0.55 * h3) + vec3(0.0, up_speed * h3, 0.0);
	} else {
		// crown: out and up from the impact, leaning along the jet
		vec3 flat_dir = side * cos(ph) + jet_dir * sin(ph);
		vel = flat_dir * speed * (0.35 + 0.65 * h1) + vec3(0.0, up_speed * (0.45 + 0.75 * h3), 0.0) + jet_dir * speed * 0.25;
	}
	vec3 pos = vel * tau + vec3(0.0, 0.5 * gravity_y * tau * tau, 0.0);
	vec3 vcur = vel + vec3(0.0, gravity_y * tau, 0.0);
	float wy = MODEL_MATRIX[3].y + pos.y;
	float alive = step(0.0, tau) * step(tau, life) * step(ground_y, wy);
	float k = clamp(tau / life, 0.0, 1.0);
	v_alpha = alive * smoothstep(0.0, 0.05, tau) * (1.0 - smoothstep(0.65, 1.0, k)) * intensity;
	v_glint = pow(abs(sin(age * 23.0 + seed * 61.0)), 14.0);

	// a camera-facing streak along the droplet's on-screen motion
	vec3 cw = (MODEL_MATRIX * vec4(pos, 1.0)).xyz;
	vec2 vs = (VIEW_MATRIX * vec4(vcur, 0.0)).xy;
	float sl = length(vs);
	vec2 ax = sl > 0.0001 ? vs / sl : vec2(0.0, 1.0);
	vec2 pe = vec2(-ax.y, ax.x);
	float len = size * (1.8 + clamp(length(vcur) * 0.32, 0.0, 3.6)) * alive;
	float wid = size * 0.8 * alive;
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], vec4(cw, 1.0));
	VERTEX = vec3(ax * VERTEX.x * len + pe * VERTEX.y * wid, 0.0);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float e = length(p * vec2(1.0, 1.0));
	float body = smoothstep(1.0, 0.35, e);
	float core = smoothstep(0.55, 0.0, e);
	vec3 col = mix(vec3(0.66, 0.86, 1.0), vec3(1.0), 0.35 + 0.5 * v_glint) * light_col;
	ALBEDO = col * (0.9 + 0.9 * v_glint + 0.4 * core);
	ALPHA = clamp(v_alpha * body * (0.55 + 0.45 * core), 0.0, 1.0);
}
