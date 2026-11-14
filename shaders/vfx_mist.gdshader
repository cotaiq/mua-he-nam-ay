shader_type spatial;
// Soft billboard puffs of spray / foam / mist for the VFX-wave skills. Same
// instance convention as vfx_water_drops: origin = birth point, INSTANCE_CUSTOM
// = (birth, life, size, seed). Puffs drift out from the birth point, damped, rise
// a little and swell as they fade. Depth-faded against the scene so they never
// cut hard lines through the grass or the ground.
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, fog_disabled;

#include "res://shaders/vfx_noise.gdshaderinc"

uniform float age = 0.0;
uniform vec3 jet_dir = vec3(0.0, 0.0, -1.0);
uniform float drift = 1.0;      // outward speed of the puffs
uniform float rise = 0.35;      // m/s upwards
uniform float growth = 1.8;     // size gain over the life
uniform float forward = 0.0;    // speed carried along the jet
uniform float peak = 0.30;      // peak opacity
uniform vec3 tint = vec3(0.86, 0.94, 1.0);
uniform vec3 light_col = vec3(1.0);
uniform sampler2D depth_tex : hint_depth_texture, repeat_disable, filter_nearest;

varying float v_alpha;
varying float v_seed;

void vertex() {
	float birth = INSTANCE_CUSTOM.x;
	float life = max(INSTANCE_CUSTOM.y, 0.01);
	float size = INSTANCE_CUSTOM.z;
	float seed = INSTANCE_CUSTOM.w;
	float tau = age - birth;
	float k = clamp(tau / life, 0.0, 1.0);
	float alive = step(0.0, tau) * step(tau, life);
	float ph = vfx_hash11(seed + 2.1) * 6.2831853;
	float h1 = vfx_hash11(seed + 7.7);
	vec3 side = normalize(cross(jet_dir, vec3(0.0, 1.0, 0.0)) + vec3(0.0001));
	vec3 dirv = side * cos(ph) + vec3(0.0, 0.55 * sin(ph), 0.0) + jet_dir * 0.35 * (h1 - 0.3);
	// damped drift: distance = v * (1 - exp(-d t)) / d
	float d = 2.2;
	float travel = (1.0 - exp(-d * max(tau, 0.0))) / d;
	vec3 off = dirv * drift * (0.4 + h1) * travel + vec3(0.0, rise * (0.5 + h1) * max(tau, 0.0), 0.0) + jet_dir * forward * travel;
	float sz = size * (0.55 + growth * k) * alive;
	v_alpha = alive * smoothstep(0.0, 0.12, k) * (1.0 - smoothstep(0.35, 1.0, k)) * peak;
	v_seed = seed;
	vec3 center_world = (MODEL_MATRIX * vec4(off, 1.0)).xyz;
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], vec4(center_world, 1.0));
	VERTEX = vec3(VERTEX.xy * sz, 0.0);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float d = length(p);
	float n = vfx_vnoise(UV * 4.5 + vec2(v_seed * 3.1, v_seed * 1.7) + vec2(age * 0.4, 0.0));
	float a = smoothstep(1.0, 0.15, d) * (0.55 + 0.6 * n);
	// soft particles: fade where the puff meets the scene
	float depth = textureLod(depth_tex, SCREEN_UV, 0.0).r;
	vec3 ndc = vec3(SCREEN_UV * 2.0 - 1.0, depth);
	vec4 vw = INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
	vw.xyz /= vw.w;
	float soft = clamp((VERTEX.z - vw.z) * 2.5 + 0.2, 0.0, 1.0);
	ALBEDO = tint * light_col * (0.9 + 0.25 * n);
	ALPHA = clamp(a * v_alpha * soft, 0.0, 1.0);
}
