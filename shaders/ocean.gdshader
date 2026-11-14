shader_type spatial;
render_mode blend_mix, depth_draw_always, cull_disabled, diffuse_burley, specular_schlick_ggx;
// Outer World ocean (Task 5, fix round 1): 5-component Gerstner surf,
// depth-tinted water (teal shallows -> deep blue), Fresnel + a screen-space
// reflection march (same technique as realism_water.gdshader), and
// "song bien vo trang xoa": parallel breaker bands, foam near the shoreline,
// and a swash sheet that slides up the sand and recedes.
//
// The mesh (Ocean.gd) is a pool of flat unit-quad chunks; all wave motion
// and shading happens here from world position. depth_tex is a one-time
// R16F bake of the world's overview heightfield (Ocean._build_depth_texture)
// covering the whole 4096 m square at depth_origin/depth_size, giving "how
// deep is the water / how high is the land" at any world XZ.
//
// shore_dist_tex is a SECOND bake at the same grid: a real unsigned
// distance-to-waterline field (Ocean._build_shore_dist_texture, a 2-pass
// chamfer distance transform over the depth grid), valid on both the land
// and water side of the coast. Fix round 1 replaced the old "water depth as
// a shore-distance proxy" with this true field -- depth follows local
// seafloor bumps, not the actual winding coastline, and using it as a
// breaker/foam phase aliased into the reported quilted-checkerboard look.
// The real distance field gives smooth bands that hug the shore, and lets
// foam/swash be confined to an actual few-metre band around the waterline
// instead of blowing out to full white across all dry land in the chunk.
//
// swash_phase is declared global by Task 3 (world_terrain.gdshader) and
// driven every frame by Ocean.gd via RenderingServer.global_shader_parameter_set.
//
// FFT waves (2026-10-24, game/world/OceanFFT.gd): with use_fft the open sea
// is displaced and lit from three FFT cascades (fft_disp: choppy shift,
// height, whitecap foam; fft_slope: slopes) instead of the Gerstner sum,
// with sub-surface glow through the crests, Beer-Lambert absorption over the
// real seabed (the depth buffer) and whitecaps where the surface folds. The
// smaller cascades fade out with distance (no shimmering).
global uniform float swash_phase;
global uniform vec4 water_sun; // xyz toward the sun, w daylight (Realism.update_time)

uniform bool use_fft = false;
uniform sampler2DArray fft_disp : filter_linear, repeat_enable;
uniform sampler2DArray fft_slope : filter_linear, repeat_enable;
uniform vec3 fft_len = vec3(250.0, 47.0, 11.0);
uniform vec3 sss_color : source_color = vec3(0.1, 0.55, 0.5);
uniform vec3 absorb = vec3(0.8, 0.13, 0.085); // per metre: clear tropical sea (red goes first: turquoise over sand)
uniform sampler2D caustic_tex : filter_linear_mipmap, repeat_enable; // cell edges (Ocean.gd makes it)
uniform float caustic_strength = 1.4;
uniform vec3 scatter_color : source_color = vec3(0.02, 0.16, 0.24);

uniform sampler2D depth_tex : filter_linear, repeat_disable;
uniform sampler2D shore_dist_tex : filter_linear, repeat_disable;
// Ocean-fix (oceanfix-report): 1 where Ocean.gd's flood-filled sea mask says
// open sea, 0 on land (the village core, inland ponds/paddies, the city
// river beyond its tidal reach) -- depth_tex/shore_dist_tex are already
// corrected against this same mask, but a chunk that straddles the coast
// still needs a per-fragment cut so no residual water shading bleeds onto
// the land half. Bilinear filtering gives the 0->1 transition a free soft
// edge across the DEPTH_STEP texel it crosses.
uniform sampler2D sea_mask_tex : filter_linear, repeat_disable;
uniform vec2 depth_origin = vec2(0.0, 0.0);
uniform float depth_size = 4096.0;
uniform float sea_level = 0.0;

// LOD seam fix (clipmap morphing): near a chunk's outer edge -- the border
// shared with the next, coarser LOD level -- vertices morph toward that
// coarser level's grid so the shared boundary's vertices coincide exactly on
// both sides, eliminating the T-junction crack/seam that a naive multi-
// resolution clipmap shows at every ring boundary. Set per chunk by
// Ocean.gd._layout_level via set_instance_shader_parameter. Defaults keep
// morph off (never triggers) for any chunk that doesn't set them.
instance uniform float morph_low = 1.0e8;
instance uniform float morph_high = 1.0e8;
instance uniform float morph_next_step = 1.0;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform sampler2D depth_buffer_tex : hint_depth_texture, filter_nearest;

uniform vec3 shallow_color : source_color = vec3(0.06, 0.58, 0.62); // saturated tropical teal
uniform vec3 deep_color : source_color = vec3(0.02, 0.2, 0.36);
uniform vec3 foam_color : source_color = vec3(0.96, 0.98, 0.99);
uniform float surf_height = 1.15; // the biggest breaker's height where the shelf shoals (m); each crest has its own share
uniform float surf_k = 0.42; // breaker spacing: 2π/k ≈ 15 m between crests
uniform float surf_speed = 2.2; // crests run shoreward (~5 m/s)
uniform int debug_view = 0; // 1 foam only, 2 body only, 3 reflection only, 4 thick0
uniform float swash_lift = 0.22; // m the surface rises at the waterline as a wave runs up
uniform float deep_at = 9.0; // metres of water depth at which the deep colour is fully reached

// 5 Gerstner components, set once by Ocean.gd (amplitude, wavelength,
// direction, angular speed).
uniform float wave0_amp = 0.6; uniform float wave0_len = 60.0; uniform vec2 wave0_dir = vec2(-0.68, -0.73); uniform float wave0_speed = 0.62;
uniform float wave1_amp = 0.35; uniform float wave1_len = 34.0; uniform vec2 wave1_dir = vec2(-0.55, -0.84); uniform float wave1_speed = 0.86;
uniform float wave2_amp = 0.2; uniform float wave2_len = 18.0; uniform vec2 wave2_dir = vec2(-0.82, -0.52); uniform float wave2_speed = 1.15;
uniform float wave3_amp = 0.1; uniform float wave3_len = 9.0; uniform vec2 wave3_dir = vec2(-0.45, -0.9); uniform float wave3_speed = 1.55;
uniform float wave4_amp = 0.05; uniform float wave4_len = 4.0; uniform vec2 wave4_dir = vec2(-0.9, -0.35); uniform float wave4_speed = 2.2;

varying vec3 v_world;
varying float v_water_depth; // metres of water above the seafloor at this vertex's (undisplaced) XZ
varying float v_shore_dist; // metres to the true waterline (unsigned, valid on both sides)
varying float v_sea_mask; // 0..1, Ocean.gd's flood-filled sea mask (bilinear-softened at the boundary)
varying vec2 v_grad; // wave slope, used to build the world-space normal in fragment()
varying vec2 v_base; // the vertex's XZ before the waves moved it (the FFT textures are looked up there)
varying float v_wave_t; // how much of the open-sea waves are on here (0 on the beach)
varying float v_height; // wave height over the still surface
varying vec3 v_surf; // surf wave phase u, how high it stands (not yet broken), how broken
varying vec2 v_swash; // swash phase, how much of the swash band this is

float depth_at(vec2 world_xz) {
	vec2 uv = (world_xz - depth_origin) / depth_size;
	uv = clamp(uv, 0.0, 1.0);
	return texture(depth_tex, uv).r;
}

float shore_dist_at(vec2 world_xz) {
	vec2 uv = (world_xz - depth_origin) / depth_size;
	uv = clamp(uv, 0.0, 1.0);
	return texture(shore_dist_tex, uv).r;
}

float sea_mask_at(vec2 world_xz) {
	vec2 uv = (world_xz - depth_origin) / depth_size;
	uv = clamp(uv, 0.0, 1.0);
	return texture(sea_mask_tex, uv).r;
}

vec3 gerstner(vec2 xz, float amp, float wavelength, vec2 dir, float speed, out vec2 grad) {
	vec2 d = normalize(dir);
	float k = TAU / max(wavelength, 0.01);
	float phase = dot(d, xz) * k - TIME * speed;
	float s = sin(phase);
	float c = cos(phase);
	float steep = clamp(amp * k, 0.0, 0.9) / max(k, 0.001); // Choppiness capped so crests don't fold over
	grad = d * (amp * k * c);
	return vec3(d.x * steep * c, amp * s, d.y * steep * c);
}

// cheap hash-based value noise (no texture dependency)
float hash21(vec2 p) {
	p = fract(p * vec2(0.1031, 0.1173) + vec2(0.37, 0.71));
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

// The lattice wraps every 256 cells: hashing raw world coordinates (x ~ 1300
// m times the octave scale) lost float precision and the foam came out in
// square blocks.
float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 i0 = mod(i, 256.0);
	vec2 i1 = mod(i + 1.0, 256.0);
	float a = hash21(i0);
	float b = hash21(vec2(i1.x, i0.y));
	float c = hash21(vec2(i0.x, i1.y));
	float d = hash21(i1);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

// 3-octave fbm with a per-octave rotation, so the underlying value-noise
// lattice doesn't show through as an axis-aligned grid/checkerboard (a
// single-octave value_noise sampled at a fixed frequency tiles visibly --
// this was a real contributor to the reported "quilted" surf look).
const mat2 NOISE_ROT = mat2(vec2(0.80, 0.60), vec2(-0.60, 0.80));
float fbm(vec2 p) {
	float f = 0.0;
	float amp = 0.55;
	for (int i = 0; i < 3; i++) {
		f += amp * value_noise(p);
		p = NOISE_ROT * p * 2.03;
		amp *= 0.55;
	}
	return f;
}

// ---- the surf train. One regular sine looked machine-made: every crest
// the same height, 15 m apart, dead parallel to the beach. Instead:
//  * the crest lines bend and drift (a slow noise offset on the phase), and
//    the spacing breathes a little along the coast;
//  * every crest has its own height (hash of its index n, which stays with
//    the crest as it runs in) inside sets: a few big ones, then a lull
//    (SET_LEN waves per set);
//  * along each crest the height swells and fades, so it peaks in places
//    and breaks there first, peeling sideways;
//  * a bigger wave breaks in deeper water (break depth ~1.3 x height).
const float SET_LEN = 7.0;
const float BREAK_C = 0.14; // where the crest sits in a surf wave (a steep front, a long back)

float surf_phase(vec2 xz, float shore_d) {
	float bend = (value_noise(xz * 0.009 + vec2(TIME * 0.004, 0.0)) - 0.5) * 9.0
		+ (value_noise(xz * 0.027 + vec2(0.0, TIME * 0.01)) - 0.5) * 2.5;
	float k = surf_k * (0.88 + 0.24 * value_noise(xz * 0.004 + vec2(7.3, 1.1)));
	return shore_d * k + TIME * surf_speed + bend;
}

// Height factor 0..1.25 of the crest that phase ph belongs to, at xz.
float surf_amp(vec2 xz, float ph) {
	float n = floor(ph / TAU); // changes in the trough, where the wave has no height
	float own = 0.45 + 0.55 * hash21(vec2(n * 0.137, 3.7));
	float set_ph = n / SET_LEN + hash21(vec2(floor(n / SET_LEN), 9.1)) * 0.3;
	float set_env = 0.45 + 0.55 * pow(0.5 + 0.5 * sin(set_ph * TAU), 1.5);
	float along = 0.45 + 0.85 * value_noise(xz * 0.035 + vec2(n * 3.17, n * 1.31));
	return own * set_env * along * 1.25;
}

// The open sea's swell strength wanders over a few hundred metres, so the
// FFT tiles never read as one pattern stamped over and over.
float sea_var(vec2 xz) {
	return 0.65 + 0.7 * value_noise(xz * 0.0035 + vec2(3.1, 8.2));
}


// Height 0..1 of a surf wave at u (0 trough in front, BREAK_C crest).
float breaker_shape(float u) {
	u = fract(u);
	if (u < BREAK_C) {
		return pow(sin(u / BREAK_C * 1.5707963), 1.6);
	}
	return pow(1.0 - (u - BREAK_C) / (1.0 - BREAK_C), 2.4);
}

// How far the crest leans over its front face (0..1).
float breaker_lean(float u) {
	u = fract(u);
	return exp(-pow((u - BREAK_C * 0.75) / 0.07, 2.0));
}

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;

	// LOD seam fix: within [morph_low, morph_high] of the camera, blend this
	// vertex's XZ toward the position it would have on the next, coarser
	// LOD level's grid. At morph_high (the level's outer boundary, shared
	// with the coarser level's inner boundary) morph reaches 1.0 and the
	// vertex sits exactly on a coarse-grid point, so the two meshes' shared
	// edge has identical vertices on both sides -- no crack, no visible seam.
	float cam_dist = length(wp.xz - CAMERA_POSITION_WORLD.xz);
	float morph = clamp((cam_dist - morph_low) / max(morph_high - morph_low, 0.001), 0.0, 1.0);
	if (morph > 0.0) {
		vec2 snapped = floor(wp.xz / morph_next_step + 0.5) * morph_next_step;
		wp.xz = mix(wp.xz, snapped, morph);
	}

	vec2 grad_sum = vec2(0.0);
	vec2 g;
	vec3 disp = vec3(0.0);
	v_base = wp.xz;
	if (use_fft) {
		// the two long cascades move the vertices; the ripples only light them
		disp = textureLod(fft_disp, vec3(wp.xz / fft_len.x, 0.0), 0.0).xyz;
		disp += textureLod(fft_disp, vec3(wp.xz / fft_len.y, 1.0), 0.0).xyz * (1.0 - smoothstep(30.0, 120.0, cam_dist));
		disp *= sea_var(wp.xz);
	} else {
		disp += gerstner(wp.xz, wave0_amp, wave0_len, wave0_dir, wave0_speed, g); grad_sum += g;
		disp += gerstner(wp.xz, wave1_amp, wave1_len, wave1_dir, wave1_speed, g); grad_sum += g;
		disp += gerstner(wp.xz, wave2_amp, wave2_len, wave2_dir, wave2_speed, g); grad_sum += g;
		disp += gerstner(wp.xz, wave3_amp, wave3_len, wave3_dir, wave3_speed, g); grad_sum += g;
		disp += gerstner(wp.xz, wave4_amp, wave4_len, wave4_dir, wave4_speed, g); grad_sum += g;
	}
	v_height = disp.y;

	float land_h = depth_at(wp.xz);
	v_water_depth = sea_level - land_h;
	v_shore_dist = shore_dist_at(wp.xz);
	v_sea_mask = sea_mask_at(wp.xz);
	// ---- surf: swells that feel the bottom, stand up, lean toward the beach
	// and break. The crest runs shoreward (bph grows with time); u is where a
	// point sits in its wave: 0 trough, BREAK_C crest, the long back side to
	// 1. Grows from 5 m of water, breaks about 1 m deep and runs on as a
	// lower bore of whitewater, gone on the sand.
	vec2 sd_grad = vec2(shore_dist_at(wp.xz + vec2(2.0, 0.0)) - v_shore_dist, shore_dist_at(wp.xz + vec2(0.0, 2.0)) - v_shore_dist) * 0.5;
	vec2 to_shore = -sd_grad / max(length(sd_grad), 1e-4);
	float near = smoothstep(80.0, 20.0, v_shore_dist);
	float alive = smoothstep(0.02, 0.35, v_water_depth);
	float bph = surf_phase(wp.xz, v_shore_dist);
	float u = fract(bph / TAU);
	float amp = surf_amp(wp.xz, bph);
	float hb = surf_height * amp; // this crest's height here
	float grow = smoothstep(4.0 + hb * 3.0, 1.2 + hb * 1.2, v_water_depth);
	float broken = smoothstep(hb * 1.5 + 0.35, hb * 1.05 + 0.15, v_water_depth);
	float H = hb * near * alive * grow * (1.0 - 0.7 * broken);
	vec3 sdisp = vec3(0.0, H * breaker_shape(u), 0.0);
	sdisp.xz = to_shore * H * breaker_lean(u) * (0.5 + 1.3 * grow * (1.0 - broken));
	float dh = (breaker_shape(u + 0.01) - breaker_shape(u - 0.01)) / 0.02 * surf_k / TAU;
	v_surf = vec3(amp, grow * (1.0 - broken) * near * alive, broken * near * alive);
	// swash: the whole surface near the waterline rises and falls with each
	// spent wave, so the water really runs up the sloping sand and drains
	// back (the edge is where it meets the sand, found per pixel in
	// fragment()). The phase wanders along the shore.
	float psi = swash_phase + sin(wp.x * 0.031 + wp.z * 0.017) * 1.3 + sin(wp.x * 0.012 - wp.z * 0.027) * 1.6;
	float swash_band = (1.0 - smoothstep(4.0, 16.0, v_shore_dist)) * smoothstep(1.4, 0.3, v_water_depth);
	sdisp.y += swash_lift * (0.5 + 0.5 * sin(psi)) * swash_band;
	v_swash = vec2(psi, swash_band);
	// fade the open-sea waves out over the shallows so they don't lift dry
	// sand into the air; fully on by 1.5 m of water depth
	float wave_t = smoothstep(-0.3, 1.5, v_water_depth);
	mat4 inv_model = inverse(MODEL_MATRIX);
	VERTEX = (inv_model * vec4(wp, 1.0)).xyz + (inv_model * vec4(disp * wave_t + sdisp, 0.0)).xyz;
	v_grad = grad_sum * wave_t + sd_grad * H * dh;
	v_wave_t = wave_t;
	v_height = disp.y * wave_t + sdisp.y;
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float fresnel_guess(vec3 view_dir, vec3 vn) {
	return 0.02 + 0.98 * pow(1.0 - clamp(dot(-view_dir, vn), 0.0, 1.0), 5.0);
}

void fragment() {
	float depth = v_water_depth; // metres of water; <=0 means the point is on dry land

	// Ocean-fix: outside the real sea (village core, inland ponds/paddies,
	// the city river past its tidal reach) there is nothing to draw at all
	// once we're clear of the shore band -- depth_tex/shore_dist_tex are
	// already corrected against the same mask, so this only bites for a
	// chunk that straddles land the depth correction alone didn't catch.
	// Kept soft (not a hard cutoff) within SHORE_BAND so the swash sheet at
	// an actual coastline isn't clipped by the mask's own texel edge.
	if (v_sea_mask < 0.02 && v_shore_dist > 24.0) {
		discard;
	}

	// ---- depth colour: shallow teal -> deep blue, plus refraction/absorption
	float dcol_t = clamp(depth / deep_at, 0.0, 1.0);
	vec3 body = mix(shallow_color, deep_color, dcol_t);

	vec3 view_dir = normalize(VERTEX);
	float cam_d = length(v_world - CAMERA_POSITION_WORLD);
	vec2 fslope = vec2(0.0);
	float whitecap = 0.0;
	if (use_fft) {
		vec4 s0 = texture(fft_slope, vec3(v_base / fft_len.x, 0.0));
		vec4 s1 = texture(fft_slope, vec3(v_base / fft_len.y, 1.0));
		vec4 s2 = texture(fft_slope, vec3(v_base / fft_len.z, 2.0));
		// each cascade fades out before its waves get smaller than a pixel
		float f1 = 1.0 - smoothstep(110.0, 420.0, cam_d);
		float f2 = 1.0 - smoothstep(8.0, 45.0, cam_d);
		fslope = ((s0.xy + s1.xy * f1) * sea_var(v_base) + s2.xy * f2) * v_wave_t;
		float fo = texture(fft_disp, vec3(v_base / fft_len.x, 0.0)).a + texture(fft_disp, vec3(v_base / fft_len.y, 1.0)).a * 0.6 * f1;
		// whitecaps: torn, lacy patches where the crests fold, not flat blobs
		float lacy = fbm(v_base * 0.9 + vec2(TIME * 0.11, -TIME * 0.07));
		whitecap = smoothstep(0.3, 0.8, fo * (0.45 + lacy)) * v_wave_t * smoothstep(1.0, 3.0, depth) * (1.0 - smoothstep(300.0, 900.0, cam_d) * 0.7);
	}
	vec3 wn = normalize(vec3(-v_grad.x - fslope.x, 1.0, -v_grad.y - fslope.y));
	vec3 vn = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
	float raw_d = texture(depth_buffer_tex, SCREEN_UV).r;
	vec4 rv = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, raw_d, 1.0);
	float thick0 = max(-rv.z / rv.w + VERTEX.z, 0.0); // metres of water the eye looks through
	// refract by the waves' tilt only (the flat surface's own up vector would
	// shift the whole picture), and never sample past the screen's edge
	vec3 up_v = (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz;
	vec2 ruv = clamp(SCREEN_UV + (vn - up_v).xy * 0.05 * clamp(thick0, 0.0, 1.0), vec2(0.001), vec2(0.999));
	vec3 refr = textureLod(screen_tex, ruv, 0.0).rgb;
	if (use_fft) {
		// Beer-Lambert over the real seabed: the sand shows through the
		// shallows, then turquoise, then deep blue
		float daylight = clamp(water_sun.w, 0.0, 1.0);
		// caustics: the waves focus the sun into a moving web on the sand of
		// the shallows (bed position from the depth buffer, projected along
		// the sun), strongest a metre or two down
		vec4 bv = INV_VIEW_MATRIX * vec4(rv.xyz / rv.w, 1.0);
		float bed_depth = max(sea_level - bv.y, 0.0);
		vec2 cxz = bv.xz - water_sun.xz / max(water_sun.y, 0.25) * bed_depth;
		float c1 = texture(caustic_tex, cxz * 0.35 + vec2(TIME * 0.043, TIME * 0.021)).r;
		float c2 = texture(caustic_tex, cxz * 0.47 + vec2(-TIME * 0.031, TIME * 0.037)).r;
		float web = pow(min(c1, c2), 6.0) * 1.6;
		float reach = smoothstep(0.05, 0.5, bed_depth) * (1.0 - smoothstep(2.5, 7.0, bed_depth)) * (1.0 - smoothstep(30.0, 90.0, cam_d));
		refr *= 1.0 + web * caustic_strength * reach * clamp(water_sun.w, 0.0, 1.0) * max(water_sun.y, 0.0);
		vec3 trans = exp(-absorb * min(thick0, 60.0));
		vec3 inscatter = mix(shallow_color * 0.55, deep_color, dcol_t) * (0.35 + 0.65 * daylight) + scatter_color * 0.3;
		body = refr * trans + inscatter * (1.0 - trans);
		// light through the thin crests (sub-surface glow), toward the sun
		vec3 to_sun = normalize(water_sun.xyz);
		vec3 eye_dir = normalize(v_world - CAMERA_POSITION_WORLD);
		float back = pow(clamp(dot(eye_dir, to_sun) * 0.5 + 0.5, 0.0, 1.0), 3.0) + 0.25;
		float crest_h = clamp(v_height * 0.9 + 0.15, 0.0, 1.5);
		body += sss_color * crest_h * back * daylight * 0.55 * (1.0 - fresnel_guess(view_dir, vn));
	} else {
		body = mix(refr * body * 1.15, body, clamp(depth / 1.5, 0.0, 1.0));
	}

	// ---- SSR (screen-space reflection march, view space; mirrors realism_water.gdshader)
	vec3 r = reflect(view_dir, vn);
	vec3 refl = vec3(0.0);
	float hit = 0.0;
	if (r.z < 0.2) {
		vec3 pos = VERTEX;
		float step_len = 0.3;
		for (int i = 0; i < 22; i++) {
			pos += r * step_len;
			step_len *= 1.15;
			vec4 clip = PROJECTION_MATRIX * vec4(pos, 1.0);
			vec2 uv = clip.xy / clip.w * 0.5 + 0.5;
			if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0) break;
			float scene_d = texture(depth_buffer_tex, uv).r;
			vec4 v = INV_PROJECTION_MATRIX * vec4(uv * 2.0 - 1.0, scene_d, 1.0);
			float scene = -v.z / v.w;
			float ray = -pos.z;
			if (ray > scene && ray - scene < step_len * 2.5) {
				vec2 edge = smoothstep(vec2(0.0), vec2(0.1), uv) * smoothstep(vec2(1.0), vec2(0.9), uv);
				hit = edge.x * edge.y;
				refl = textureLod(screen_tex, uv, 0.0).rgb;
				break;
			}
		}
	}
	float fres = 0.02 + 0.98 * pow(1.0 - clamp(dot(-view_dir, vn), 0.0, 1.0), 5.0);

	// ---- surf: breaker bands running parallel to the true coastline, using
	// the baked shore_dist field (see header note) rather than water depth,
	// plus foam confined to an actual few-metre band around the waterline
	// and a swash sheet that slides up the sand with swash_phase.
	float shore_d = v_shore_dist; // metres to the waterline, unsigned, both sides
	float in_water = smoothstep(-0.15, 0.15, depth); // 0 on dry land, 1 in water, soft across the waterline
	float band_env = 1.0 - smoothstep(0.0, 40.0, shore_d); // surf effects fade out ~40 m from shore

	// surf foam, from the same waves as the vertex stage (v_surf):
	//  * a standing wave spills a ragged white lip down its front face;
	//  * once broken, a bore of churned whitewater rolls in on the front
	//    and leaves a trail of lace behind it that thins out and drains;
	//  * the spent wave runs up the sand as a thin sheet with a frothy edge.
	// Every band is torn by noise at two scales, so no line runs flat and
	// even along the coast.
	float u = fract(surf_phase(v_base, shore_d) / TAU);
	float wave_amp = v_surf.x;
	float standing = v_surf.y;
	float brk = v_surf.z;
	float churn = fbm(v_world.xz * 0.55 + vec2(TIME * 0.6, -TIME * 0.35));
	float lace = fbm(v_world.xz * 1.7 + vec2(-TIME * 0.2, TIME * 0.3)) * 0.6 + fbm(v_world.xz * 4.1 + vec2(TIME * 0.4, 0.0)) * 0.4;
	float big = fbm(v_world.xz * 0.06 + vec2(TIME * 0.03, 0.0)); // where the set breaks harder along the shore
	float tear = smoothstep(0.32, 0.62, lace + churn * 0.45);
	float front = smoothstep(0.0, 0.03, u) * (1.0 - smoothstep(BREAK_C - 0.01, BREAK_C + 0.05, u));
	// the lip spills only where this crest is about to break (its own height
	// against the depth), as broken, torn tufts along the top, not a ribbon
	float hbf = surf_height * wave_amp;
	float spill = smoothstep(hbf * 2.0 + 0.5, hbf * 1.15 + 0.15, depth);
	float tufts = smoothstep(0.5, 0.72, lace + churn * 0.35 + spill * 0.25);
	float lip = front * standing * spill * tufts;
	// the bore: a narrow roll of white just behind the front, ragged on both edges
	float bore_w = 0.02 + 0.1 * lace * wave_amp;
	float bore = smoothstep(0.0, 0.015, u) * (1.0 - smoothstep(BREAK_C * 0.5, BREAK_C * 0.5 + bore_w, u)) * smoothstep(0.45, 0.68, churn * 0.7 + lace * 0.5 + wave_amp * 0.15);
	// behind it, lace: streaks and holes that thin out toward the next wave
	float age = smoothstep(BREAK_C, 0.75, u);
	float trail = (1.0 - age) * smoothstep(0.56 + age * 0.12, 0.7 + age * 0.12, lace + churn * 0.35) * 0.8;
	float crest = lip + brk * (bore + trail) * smoothstep(0.15, 0.55, wave_amp * (0.6 + big * 0.8));
	// foam left floating in the shallows between the waves
	float spent = (1.0 - smoothstep(0.5, 6.0, shore_d)) * in_water * smoothstep(0.62, 0.8, lace + churn * 0.3) * 0.6;
	float foam = clamp(crest + spent + whitecap, 0.0, 1.0);
	foam = smoothstep(0.05, 0.6, foam); // punchy: foam reads white, not grey
	// close up, foam is bubbles and holes, not flat paint
	float near_f = 1.0 - smoothstep(6.0, 30.0, cam_d);
	float bubbles = fbm(v_world.xz * 7.0 + vec2(TIME * 0.3, -TIME * 0.2)) * 0.6 + fbm(v_world.xz * 19.0) * 0.4;
	foam *= mix(1.0, smoothstep(0.25, 0.62, bubbles + foam * 0.25), near_f);

	// swash edge: where the risen surface meets the sand. thick0 is the real
	// water depth the eye looks through (depth buffer), so the edge follows
	// the drawn beach exactly, not the 8 m depth grid. A fresh run-up has a
	// white frothy rim; draining water leaves bubbles and a glassy film.
	float rising = smoothstep(-0.2, 0.5, cos(v_swash.x));
	float film = 1.0 - smoothstep(0.0, 0.04 + 0.06 * rising, thick0);
	float rim = film * v_swash.y * smoothstep(0.5, 0.72, lace + churn * 0.3 + rising * 0.15) * mix(0.4, 0.95, rising);
	rim += (1.0 - smoothstep(0.0, 0.2, thick0)) * v_swash.y * (1.0 - rising) * smoothstep(0.6, 0.8, lace) * 0.5;
	foam = clamp(foam + rim, 0.0, 1.0);

	// a standing surf wave: its steep front face is darker (the eye looks
	// into deep water through it) and the thin lip glows green-blue with the
	// light coming through it
	float face = (1.0 - smoothstep(BREAK_C * 0.4, BREAK_C, u)) * smoothstep(0.0, 0.02, u) * standing;
	float tip = exp(-pow((u - BREAK_C * 0.85) / 0.03, 2.0)) * standing;
	body = mix(body, body * 0.62, face * 0.8) + sss_color * tip * 0.35 * clamp(water_sun.w, 0.0, 1.0);
	vec3 water_rgb = body * (1.0 - fres) + refl * hit * fres;
	vec3 final_rgb = mix(water_rgb, foam_color, foam);
	if (debug_view == 1) { final_rgb = vec3(foam); }
	if (debug_view == 2) { final_rgb = body * (1.0 - fres); }
	if (debug_view == 3) { final_rgb = refl * hit * fres + vec3(fres, 0.0, 0.0); }
	if (debug_view == 4) { final_rgb = vec3(clamp(thick0 / 2.0, 0.0, 1.0)); }

	// a soft waterline: the last few cm of water fade into the sand (the
	// foam rim stays)
	float alpha = max(smoothstep(0.0, 0.05, thick0), foam * smoothstep(0.0, 0.01, thick0));
	if (raw_d <= 0.0 && thick0 <= 0.0) {
		alpha = 1.0; // nothing behind (open sky past the horizon)
	}
	// Soft edge into the mask boundary (bilinear on sea_mask_tex already
	// ramps 0..1 across the texel it crosses): fades any leftover swash/foam
	// out over that same band instead of a hard cut, matching the discard
	// above for the fragments it doesn't already catch.
	alpha *= clamp(v_sea_mask * 4.0, 0.0, 1.0);

	// Geometric specular anti-aliasing: the Gerstner-displaced normal is
	// high-frequency (many small wave crests per screen pixel at any
	// distance), and a low base roughness with that much per-pixel normal
	// variance is exactly what makes a PBR specular highlight sparkle into
	// a "quilted" noisy pattern under direct light -- part of the original
	// bug report was this, not just the surf bands. Widen roughness where
	// the screen-space derivative of the normal is large (Toksvig-style),
	// which smooths distant/steep water to a soft sheen instead of speckle.
	float normal_var = length(fwidth(vn));
	float spec_aa = clamp(normal_var * 3.5, 0.0, 0.55);

	ALBEDO = deep_color * 0.1;
	EMISSION = final_rgb;
	ROUGHNESS = clamp(mix(0.16, 0.4, foam) + spec_aa, 0.0, 1.0);
	METALLIC = 0.0;
	SPECULAR = mix(0.35, 0.1, foam);
	NORMAL = vn;
	ALPHA = alpha;
}
