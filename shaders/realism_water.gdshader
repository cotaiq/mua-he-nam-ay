shader_type spatial;
render_mode blend_mix, depth_draw_always, cull_back, diffuse_burley, specular_schlick_ggx;
// Valley water: streams, the canal, ponds, pools, paddies (and the city river).
//
// Flow: game/world/WaterFlow.gd bakes which way and how fast the water runs
// (flow_tex over flow_rect: rg = m/s, b = bank distance m, a = foam source);
// the city river carries the same in its vertex colour (vertex_flow). The
// wave normals are advected along it with two phases half a cycle apart and
// crossfaded (the usual flow-map trick), so a pond is glassy, the stream
// below the fall runs and breaks, and still water ripples with the wind.
// Foam: a band along the banks, wakes behind rocks and shallows, whitewater
// on fast water and round the waterfall's plunge, all carried by the flow.
// Body: Beer-Lambert absorption per channel (red goes first) over the
// refracted bed, with in-scattering; caustics on the bed, lit by the sun.
// Reflection: Fresnel, a screen-space march (quality 2+), the engine's sky
// specular elsewhere. Ripples: rings from game/world/WaterSystem.gd (the
// child wading, splashes). quality 0..3 is set by Realism.apply_quality.

global uniform vec4 water_sun; // direction to the sun (xyz), daylight 0..1 (w)
global uniform vec3 wind_state; // wind direction x, z, strength 0..1

uniform sampler2D water_normal : filter_linear_mipmap, repeat_enable;
uniform sampler2D foam_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D caustic_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D flow_tex : filter_linear, repeat_disable;
uniform vec4 flow_rect = vec4(0.0, 0.0, 1.0, 1.0); // origin x, z, size x, z (m)
uniform bool has_flow = false;
uniform bool vertex_flow = false;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;

uniform vec3 shallow_color : source_color = vec3(0.2, 0.42, 0.4);
uniform vec3 deep_color : source_color = vec3(0.02, 0.13, 0.13);
uniform vec3 scatter_color : source_color = vec3(0.08, 0.19, 0.16); // what the water itself glows with, deep down
uniform vec3 absorb = vec3(0.42, 0.13, 0.1); // per metre: clear stream water, the bed shows through
uniform vec3 foam_color : source_color = vec3(0.92, 0.95, 0.95);
uniform float absorption = 0.9; // scales absorb (kept for the older callers)
uniform float wave_scale = 0.18;
uniform float wave_strength = 0.55;
uniform float refraction = 0.035;
uniform int ssr_steps = 28;
uniform int quality = 2;
uniform float caustic_strength = 1.6;
uniform float edge_foam = 1.0; // 0 for sheets of water a few cm deep (paddies), where every pixel is "the waterline"
uniform vec4 plunge = vec4(0.0, 0.0, 0.0, 0.0); // x, z, radius, strength
uniform int ripple_count = 0;
uniform vec4 ripples[16]; // x, z, age s, strength
// where a road crosses the water on a culvert (Transit.gd): the water is not
// drawn under the road. Up to 4 rectangles: centre xz, half size (along the
// road, across it), and the road's direction (cos, sin of its yaw).
uniform int cut_count = 0;
uniform vec4 cut_rect[4];
uniform vec2 cut_dir[4];

varying vec3 v_world;
varying vec4 v_flow;

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_flow = COLOR;
}

float linear_depth(vec2 uv, mat4 inv_proj) {
	float d = texture(depth_tex, uv).r;
	vec4 v = inv_proj * vec4(uv * 2.0 - 1.0, d, 1.0);
	return -v.z / v.w;
}

// two normal-map octaves as a slope
vec2 slope_at(vec2 uv) {
	vec2 a = texture(water_normal, uv).xy * 2.0 - 1.0;
	vec2 b = texture(water_normal, uv * 2.3 + vec2(0.37, 0.11)).xy * 2.0 - 1.0;
	return a + b * 0.6;
}

void fragment() {
	for (int i = 0; i < cut_count; i++) {
		vec2 d = v_world.xz - cut_rect[i].xy;
		vec2 u = cut_dir[i];
		vec2 l = vec2(dot(d, u), dot(d, vec2(-u.y, u.x)));
		if (abs(l.x) < cut_rect[i].z && abs(l.y) < cut_rect[i].w) {
			discard;
		}
	}
	vec2 wp = v_world.xz;
	float dist = length(VERTEX);

	// ---- the flow here
	vec2 flow = vec2(0.0);
	float bank = 8.0;
	float fsrc = 0.0;
	if (has_flow) {
		vec2 fuv = (wp - flow_rect.xy) / flow_rect.zw;
		if (fuv.x > 0.0 && fuv.y > 0.0 && fuv.x < 1.0 && fuv.y < 1.0) {
			vec4 f = texture(flow_tex, fuv);
			flow = f.rg;
			bank = f.b;
			fsrc = f.a;
		}
	} else if (vertex_flow) {
		flow = (v_flow.rg * 2.0 - 1.0) * 4.0;
		bank = v_flow.b * 8.0;
		fsrc = v_flow.a;
	}
	float speed = length(flow);
	float run = clamp(speed / 2.0, 0.0, 1.0);
	// still water drifts and ripples with the wind instead
	vec2 wind = wind_state.xy * (0.08 + 0.3 * wind_state.z);
	vec2 drift = flow + wind * (1.0 - clamp(speed / 0.6, 0.0, 1.0));

	// ---- flowed wave normals: two phases half a cycle apart, crossfaded
	float cyc = 1.6 - 0.8 * run; // fast water cycles faster
	float t = TIME / cyc;
	float ph0 = fract(t);
	float ph1 = fract(t + 0.5);
	float w1 = abs(ph0 - 0.5) * 2.0; // weight of the second phase
	vec2 p = wp * wave_scale;
	vec2 adv = drift * cyc * wave_scale;
	vec2 s0 = slope_at(p - adv * ph0 + vec2(0.0, 0.31));
	vec2 s1 = slope_at(p - adv * ph1 + vec2(0.47, 0.0));
	vec2 slope = mix(s0, s1, w1);
	if (quality >= 3) {
		vec2 fine = texture(water_normal, wp * 1.1 - drift * TIME * 0.9).xy * 2.0 - 1.0;
		slope += fine * 0.25;
	}
	slope *= wave_strength * (0.45 + 1.4 * run);
	// standing waves where the stream runs over its bed: crests that stay put
	if (speed > 1.1) {
		vec2 dir = flow / speed;
		vec2 across = vec2(-dir.y, dir.x);
		float k = smoothstep(1.1, 2.6, speed);
		float a = dot(wp, dir) * 4.2 + sin(dot(wp, across) * 1.7 + TIME * 0.7) * 0.6;
		slope += dir * cos(a) * 0.35 * k;
	}
	// rings from things in the water; `ring` also bends the light onto the bed
	float ring = 0.0;
	vec2 ring_slope = vec2(0.0);
	for (int i = 0; i < ripple_count; i++) {
		vec4 r = ripples[i];
		vec2 d = wp - r.xy;
		float rd = length(d);
		float rad = 0.15 + r.z * 1.6;
		float band = exp(-pow((rd - rad) * 3.5, 2.0)) * r.w * exp(-r.z * 1.1) / (1.0 + rad);
		float wave = cos((rd - rad) * 14.0);
		ring_slope += (d / max(rd, 0.001)) * band * wave * 2.4;
		ring += band * wave;
	}
	slope += ring_slope;
	// the plunge: churned water round the foot of the fall
	float pk = 0.0;
	if (plunge.w > 0.0) {
		float pd = length(wp - plunge.xy);
		pk = plunge.w * (1.0 - smoothstep(plunge.z * 0.3, plunge.z, pd));
		vec2 churn = texture(water_normal, wp * 0.5 + vec2(TIME * 0.6, -TIME * 0.45)).xy * 2.0 - 1.0;
		slope += churn * 1.4 * pk;
	}
	slope *= 1.0 / (1.0 + dist * 0.02);
	vec3 wn = normalize(vec3(-slope.x, 1.0, slope.y));
	vec3 vn = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);

	// ---- refraction, depth absorption, in-scattering
	float surface = -VERTEX.z;
	float raw0 = linear_depth(SCREEN_UV, INV_PROJECTION_MATRIX);
	float thick0 = max(raw0 - surface, 0.0);
	// rings bend the view of the bed even where the water is only a hand deep
	vec2 ruv = SCREEN_UV + vn.xz * refraction * clamp(thick0 * 1.5, 0.0, 1.0)
		+ ring_slope * refraction * 0.6 / (1.0 + dist * 0.05);
	float floor_d = linear_depth(ruv, INV_PROJECTION_MATRIX);
	if (floor_d < surface) {
		ruv = SCREEN_UV;
		floor_d = raw0;
	}
	float thickness = max(floor_d - surface, 0.0);
	vec3 trans = exp(-absorb * absorption * thickness);
	vec3 refr = textureLod(screen_tex, ruv, 0.0).rgb;
	float daylight = clamp(water_sun.w, 0.0, 1.0);

	// caustics on the bed: two drifting cell patterns multiplied into bright webs
	if (quality >= 1 && thickness > 0.02) {
		float bd = texture(depth_tex, ruv).r;
		vec4 vp = INV_PROJECTION_MATRIX * vec4(ruv * 2.0 - 1.0, bd, 1.0);
		vp /= vp.w;
		vec3 bed = (INV_VIEW_MATRIX * vec4(vp.xyz, 1.0)).xyz;
		// the light reaching the bed came down along the sun
		vec2 cxz = bed.xz - water_sun.xz / max(water_sun.y, 0.25) * thickness * 0.5;
		vec2 cdrift = drift * TIME * 0.35;
		// the texture is bright on the cell edges: keep only the thin lines, where both agree
		float c1 = texture(caustic_tex, cxz * 0.75 + cdrift + vec2(TIME * 0.031, TIME * 0.017)).r;
		float c2 = texture(caustic_tex, cxz * 0.93 - cdrift * 0.7 + vec2(-TIME * 0.023, TIME * 0.027)).r;
		float web = pow(min(c1, c2), 7.0) * 1.4;
		// sharp in shallows, smeared and faint deeper down
		float reach = exp(-thickness * 0.8) * smoothstep(0.03, 0.2, thickness);
		refr *= 1.0 + web * caustic_strength * reach * daylight * max(water_sun.y, 0.0);
	}
	// a ring's crest focuses the sun on the bed, its trough shades it
	refr *= 1.0 + ring * 0.45 * daylight;
	vec3 inscatter = scatter_color * (0.35 + 0.65 * daylight);
	vec3 body = refr * trans * mix(vec3(1.0), shallow_color * 2.2, 0.35) + inscatter * (1.0 - trans);
	body = mix(body, deep_color, smoothstep(2.5, 6.0, thickness) * 0.6);

	// ---- reflection: Fresnel + a screen-space march (quality 2+)
	vec3 view_dir = normalize(VERTEX);
	vec3 refl = vec3(0.0);
	float hit = 0.0;
	if (quality >= 2) {
		vec3 r = reflect(view_dir, vn);
		if (r.z < 0.2) {
			vec3 pos = VERTEX;
			float step_len = 0.25 + dist * 0.02;
			int steps = quality >= 3 ? ssr_steps + 12 : ssr_steps;
			for (int i = 0; i < steps; i++) {
				pos += r * step_len;
				step_len *= 1.12;
				vec4 clip = PROJECTION_MATRIX * vec4(pos, 1.0);
				vec2 uv = clip.xy / clip.w * 0.5 + 0.5;
				if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0) break;
				float scene = linear_depth(uv, INV_PROJECTION_MATRIX);
				float ray = -pos.z;
				if (ray > scene && ray - scene < step_len * 2.5) {
					vec2 edge = smoothstep(vec2(0.0), vec2(0.12), uv) * smoothstep(vec2(1.0), vec2(0.88), uv);
					hit = edge.x * edge.y;
					refl = textureLod(screen_tex, uv, 0.0).rgb;
					break;
				}
			}
		}
	}
	float fres = 0.02 + 0.98 * pow(1.0 - clamp(dot(-view_dir, vn), 0.0, 1.0), 5.0);

	// ---- foam, carried by the flow like the waves
	// only moving water breaks: a still canal keeps a thin scum line at its walls,
	// a running stream foams along its banks and over the stones under it
	float moving = smoothstep(0.25, 1.4, speed);
	float bank_foam = (1.0 - smoothstep(0.15, 0.35 + 0.8 * moving, bank)) * (0.12 + 0.6 * moving);
	float shore_foam = (1.0 - smoothstep(0.0, 0.06, thickness)) * 0.3 * edge_foam;
	float wake = fsrc * moving;
	float rapid = smoothstep(1.6, 3.0, speed) * 0.8;
	float mask = clamp(max(max(bank_foam, shore_foam), max(max(wake, rapid), pk)), 0.0, 1.0);
	vec2 fadv = drift * cyc * 0.55;
	float f0 = texture(foam_tex, wp * 0.55 - fadv * ph0).r;
	float f1 = texture(foam_tex, wp * 0.55 - fadv * ph1 + vec2(0.5, 0.21)).r;
	float pattern = mix(f0, f1, w1);
	float foam = smoothstep(1.0 - mask, 1.0 - mask + 0.22, pattern) * mask;
	foam *= 1.0 / (1.0 + dist * 0.015);

	// refracted light is already lit: route it through emission; foam is lit like a surface
	vec3 world_view = normalize(CAMERA_POSITION_WORLD - v_world);
	vec3 sun_dir_w = normalize(water_sun.xyz + vec3(0.0, 0.001, 0.0));
	vec3 half_vec = normalize(world_view + sun_dir_w);
	float sun_glint = pow(max(dot(wn, half_vec), 0.0), 180.0) * 2.2 * daylight * (1.0 - foam);
	ALBEDO = mix(deep_color * 0.15, foam_color, foam);
	EMISSION = (body * (1.0 - fres) + refl * hit * fres) * (1.0 - foam) + vec3(1.0, 0.94, 0.82) * sun_glint;
	ROUGHNESS = mix(mix(0.035, 0.11, run), 0.7, foam);
	ROUGHNESS = mix(ROUGHNESS, 0.02, hit);
	METALLIC = 0.0;
	SPECULAR = mix(mix(0.58, 0.0, hit), 0.2, foam);
	NORMAL = vn;
	// a soft waterline instead of a cut edge on the banks
	ALPHA = clamp(thickness / 0.05, 0.0, 1.0);
	if (raw0 > 1.0e6) {
		ALPHA = 1.0;
	}
}
