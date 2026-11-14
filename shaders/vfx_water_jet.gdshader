shader_type spatial;
// Cau Nuoc (U): the high-pressure water stream. A unit tube (UV.x = along the
// jet 0..1 from the hands, UV.y = around 0..1) bent into a ballistic arc in the
// vertex stage: thin at the hands, swelling with distance, pressure waves and a
// slight wobble run along it. The head races out, then the rear detaches and the
// stream dissolves into the droplets that vfx_water_drops draws.
// The fragment refracts the screen behind it, adds a fresnel sky rim, a faint
// iridescent sheen and foam streaks that stream along the flow.
render_mode blend_mix, depth_draw_never, cull_back, diffuse_burley, specular_schlick_ggx;

#include "res://shaders/vfx_noise.gdshaderinc"

uniform float age = 0.0;
uniform float head = 1.0;      // 0..1: how far the front has travelled
uniform float tail = 0.0;      // 0..1: where the rear of the stream now starts
uniform float dissolve = 0.0;  // 0..1: the stream breaking into foam
uniform float reach = 10.0;
uniform float drop = 1.0;      // metres the end lies below the hands
uniform float arch = 0.14;     // lift of the arc in the middle
uniform float thick = 1.0;     // 1.0 normal, 1.3 near water
uniform float daylight = 1.0;
uniform vec3 tint_deep : source_color = vec3(0.03, 0.30, 0.52);
uniform vec3 tint_shallow : source_color = vec3(0.30, 0.78, 0.95);
uniform sampler2D screen_tex : hint_screen_texture, repeat_disable, filter_linear;

varying float v_u;
varying float v_a;
varying float v_r;

vec3 jet_path(float u) {
	float y = arch * 4.0 * u * (1.0 - u) - drop * u;
	return vec3(0.0, y, -u * reach);
}

void vertex() {
	float u = UV.x;
	float ang = UV.y * 6.2831853;
	vec3 c = jet_path(u);
	vec3 c2 = jet_path(u + 0.01);
	vec3 t = normalize(c2 - c);
	vec3 side = vec3(1.0, 0.0, 0.0);
	vec3 up = normalize(cross(side, t));
	vec3 ring = side * cos(ang) + up * sin(ang);

	float r = (0.05 + 0.08 * smoothstep(0.0, 0.4, u) + 0.05 * u) * thick;
	// pressure waves running down the stream and a bubbly surface
	r *= 1.0 + 0.16 * sin(u * reach * 2.4 - age * 28.0) * smoothstep(0.04, 0.35, u);
	r *= 1.0 + 0.07 * sin(u * reach * 6.0 + age * 43.0 + ang * 3.0) * u;
	// ragged, boiling silhouette: more so downstream where the stream churns
	float rag = vfx_vnoise(vec2(u * reach * 2.6 - age * 18.0, ang * 1.6 + 3.0)) - 0.5;
	r *= 1.0 + rag * (0.1 + 0.45 * smoothstep(0.25, 1.0, u));
	// round front cap and a thinning rear
	float f = head - u;
	r *= sqrt(clamp(f / 0.05, 0.0, 1.0));
	r *= smoothstep(0.0, 0.14, u - tail);
	r *= sqrt(clamp((1.0 - u) / 0.06, 0.0, 1.0)); // the far end closes into the splash
	// the whole stream sways a little, more towards the far end
	c.x += sin(age * 17.0 + u * 8.0) * 0.06 * u * thick;
	c.y += sin(age * 13.0 + u * 6.0 + 1.3) * 0.03 * u;

	VERTEX = c + ring * r;
	NORMAL = ring;
	v_u = u;
	v_a = ang;
	v_r = r;
}

// thin bright lines that run along the flow (contour lines of a slowly varying noise)
float flow_lines(float u, float ay, float speed, float freq, float seed) {
	float n = vfx_vnoise(vec2(ay * freq + seed + u * reach * 0.35, u * reach * 0.16 - age * speed));
	return 1.0 - smoothstep(0.0, 0.11, abs(n - 0.5));
}

void fragment() {
	float u = v_u;
	float nv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float fres = pow(1.0 - nv, 4.0);

	float ay = abs(v_a / 3.14159265 - 1.0);
	// foam: thin streaks along the flow plus churned patches that build up downstream
	float l1 = flow_lines(u, ay, 2.2, 7.0, 1.3);
	float l2 = flow_lines(u, ay, 3.4, 11.0, 7.7);
	float churn = vfx_fbm(vec2(u * reach * 0.9 - age * 12.0, ay * 4.0 + 2.0));
	float patch = smoothstep(0.52, 0.8, churn) * smoothstep(0.1, 0.85, u);
	float foam = clamp(max(l1 * 0.85, l2 * 0.6) + patch * 0.9 + smoothstep(head - 0.1, head, u) * 0.6, 0.0, 1.0);
	foam = max(foam, fres * 0.9);

	// dissolve: chunks of the stream tear away
	float bn = vfx_fbm(vec2(u * reach * 1.6, ay * 3.0) + vec2(5.0, age * 3.0));
	float keep = smoothstep(dissolve, dissolve + 0.18, bn * 1.15 + 0.1 - dissolve * 0.2);
	keep = mix(1.0, keep, step(0.001, dissolve));

	// body: deeper blue at the silhouette, bright cyan along the middle
	vec3 water = mix(tint_deep, tint_shallow, pow(nv, 0.8));

	vec2 off = NORMAL.xy * (0.05 - 0.02 * u) * (1.0 + 0.5 * thick);
	vec3 refr = textureLod(screen_tex, SCREEN_UV + off, 0.0).rgb;
	refr *= mix(vec3(0.8, 0.95, 1.0), water * 1.5, 0.5);
	vec3 rb = 0.5 + 0.5 * cos(6.2831853 * (vec3(0.0, 0.33, 0.67) + nv * 0.9 + u * 0.35));
	float core = pow(nv, 6.0);

	ALBEDO = mix(water * 0.3, vec3(0.8, 0.9, 0.96), foam);
	ROUGHNESS = mix(0.04, 0.5, foam);
	SPECULAR = 0.95;
	METALLIC = 0.0;
	EMISSION = water * 0.6 * (1.0 - foam) * daylight
		+ refr * (1.0 - foam) * 0.55
		+ vec3(0.9, 0.96, 1.0) * foam * 0.22 * daylight
		+ vec3(0.6, 0.85, 1.0) * core * 0.18 * daylight
		+ rb * fres * 0.12 * daylight * (1.0 - foam);
	float edge = smoothstep(0.0, 0.3, nv);
	float body = mix(0.78, 0.96, 1.0 - nv * nv);
	ALPHA = clamp(edge * mix(body, 0.97, foam) * keep, 0.0, 1.0);
}
