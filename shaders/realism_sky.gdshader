shader_type sky;
// Physically-inspired daylight sky (Preetham / Hoffman single scattering),
// a sun disc with limb darkening, two procedural cloud layers lit by the sun,
// and a night sky with stars and the moon.

uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform float turbidity = 2.0;
uniform float rayleigh = 2.2;
uniform float mie_coefficient = 0.005;
uniform float mie_directional_g = 0.8;
uniform float sun_intensity = 18.0;
uniform float exposure = 1.0;
uniform float cloud_coverage : hint_range(0.0, 1.0) = 0.5;
uniform float cloud_density : hint_range(0.0, 2.0) = 1.0;
uniform vec2 cloud_wind = vec2(0.004, 0.0015);
uniform float night_amount : hint_range(0.0, 1.0) = 0.0;
uniform vec3 moon_direction = vec3(0.3, 0.6, -0.7);
uniform vec3 sun_direction = vec3(0.3, 0.4, -0.8);
uniform vec3 ground_color : source_color = vec3(0.30, 0.31, 0.27);
// art-directed deepening of the visible day sky (not the radiance cubemap,
// so ambient light keeps its colour): richer blue, darker toward the zenith
uniform float sky_saturation = 1.7;
uniform float zenith_deepen = 0.42;


const vec3 LAMBDA = vec3(680e-9, 550e-9, 450e-9);
const vec3 TOTAL_RAYLEIGH = vec3(5.804542996261093e-6, 1.3562911419845635e-5, 3.0265902468824876e-5);
const vec3 MIE_CONST = vec3(1.8399918514433978e14, 2.7798023919660528e14, 4.0790479543861094e14);
const float CUTOFF_ANGLE = 1.6110731556870734;
const float STEEPNESS = 1.5;
const float EE = 1000.0;
const float RAYLEIGH_ZENITH = 8.4e3;
const float MIE_ZENITH = 1.25e3;
const float SUN_ANGULAR_COS = 0.99995;

float sun_energy(float zenith_cos) {
	zenith_cos = clamp(zenith_cos, -1.0, 1.0);
	return EE * max(0.0, 1.0 - exp(-((CUTOFF_ANGLE - acos(zenith_cos)) / STEEPNESS)));
}

vec3 total_mie(float t) {
	float c = (0.2 * t) * 10e-18;
	return 0.434 * c * MIE_CONST;
}

float rayleigh_phase(float c) { return (3.0 / (16.0 * PI)) * (1.0 + c * c); }

float hg_phase(float c, float g) {
	float g2 = g * g;
	return (1.0 / (4.0 * PI)) * ((1.0 - g2) / pow(1.0 - 2.0 * g * c + g2, 1.5));
}

vec3 atmosphere(vec3 dir, vec3 sun_dir, out vec3 extinction) {
	vec3 up = vec3(0.0, 1.0, 0.0);
	float e = sun_energy(dot(sun_dir, up)) * sun_intensity / 18.0;
	float fade = 1.0 - clamp(1.0 - exp(sun_dir.y), 0.0, 1.0);
	float rc = rayleigh - (1.0 * (1.0 - fade));
	vec3 beta_r = TOTAL_RAYLEIGH * rc;
	vec3 beta_m = total_mie(turbidity) * mie_coefficient;
	float zenith = acos(max(0.0, dot(up, dir)));
	float inv = 1.0 / (cos(zenith) + 0.15 * pow(93.885 - (zenith * 180.0 / PI), -1.253));
	vec3 fex = exp(-(beta_r * RAYLEIGH_ZENITH * inv + beta_m * MIE_ZENITH * inv));
	extinction = fex;
	float c = dot(dir, sun_dir);
	vec3 br_theta = beta_r * rayleigh_phase(c * 0.5 + 0.5);
	vec3 bm_theta = beta_m * hg_phase(c, mie_directional_g);
	vec3 lin = pow(e * ((br_theta + bm_theta) / (beta_r + beta_m)) * (1.0 - fex), vec3(1.5));
	lin *= mix(vec3(1.0), pow(e * ((br_theta + bm_theta) / (beta_r + beta_m)) * fex, vec3(0.5)), clamp(pow(1.0 - dot(up, sun_dir), 5.0), 0.0, 1.0));
	vec3 l0 = vec3(0.1) * fex;
	vec3 tex_color = (lin + l0) * 0.04 + vec3(0.0, 0.0003, 0.00075);
	return pow(max(tex_color, vec3(0.0)), vec3(1.0 / (1.2 + 1.2 * fade)));
}

float cloud_field(vec2 p, float coverage) {
	float n = texture(noise_tex, p).r * 0.55;
	n += texture(noise_tex, p * 2.7 + vec2(0.31, 0.17)).g * 0.28;
	n += texture(noise_tex, p * 6.1 + vec2(0.71, 0.43)).b * 0.12;
	n += texture(noise_tex, p * 13.0 + vec2(0.11, 0.89)).a * 0.05;
	return smoothstep(1.0 - coverage, 1.0 - coverage + 0.32, n);
}

float hash3(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

void sky() {
	vec3 dir = EYEDIR;
	vec3 sun_dir = normalize(sun_direction);
	vec3 fex;
	vec3 col = atmosphere(dir, sun_dir, fex);

	// ground below the horizon: dim, hazy
	float below = smoothstep(0.02, -0.12, dir.y);
	vec3 ground = ground_color * (0.25 + 0.75 * max(sun_dir.y, 0.0)) * col * 3.0 + ground_color * 0.02;
	col = mix(col, ground, below);

	if (!AT_CUBEMAP_PASS) {
		float up_k = smoothstep(0.0, 0.7, dir.y) * (1.0 - night_amount);
		float lum = dot(col, vec3(0.2126, 0.7152, 0.0722));
		col = max(mix(vec3(lum), col, mix(1.0, sky_saturation, up_k)), vec3(0.0));
		col *= 1.0 - zenith_deepen * up_k;
	}

	// sun disc with limb darkening and warm circumsolar corona halo
	float cos_sun = dot(dir, sun_dir);
	if (!AT_CUBEMAP_PASS) {
		float disc = smoothstep(SUN_ANGULAR_COS - 0.00002, SUN_ANGULAR_COS + 0.00001, cos_sun);
		float limb = 0.6 + 0.4 * sqrt(max(0.0, 1.0 - pow((1.0 - cos_sun) / (1.0 - SUN_ANGULAR_COS), 2.0)));
		float corona = pow(max(cos_sun, 0.0), 28.0) * 0.35 + pow(max(cos_sun, 0.0), 240.0) * 1.8;
		col += fex * (disc * limb * 600.0 + vec3(1.0, 0.88, 0.68) * corona) * (1.0 - below) * (1.0 - night_amount);
	}

	// night: moon-lit blue sky, Milky Way glow, stars with colour temperature, moon disc
	vec3 night_col = vec3(0.0035, 0.006, 0.013) * (1.0 + 2.5 * pow(max(0.0, 1.0 - dir.y), 3.0));
	vec3 mdir = normalize(moon_direction);
	float cos_moon = dot(dir, mdir);
	night_col += vec3(0.05, 0.058, 0.072) * pow(max(cos_moon, 0.0), 12.0);
	night_col += vec3(0.12, 0.11, 0.095) * pow(max(cos_moon, 0.0), 96.0);
	if (!AT_CUBEMAP_PASS && dir.y > 0.0) {
		// faint Milky Way band across the night dome
		float mw_band = exp(-pow((dir.x * 0.65 + dir.z * 0.45 - dir.y * 0.25) * 3.8, 2.0));
		float mw_tex = texture(noise_tex, dir.xz * 0.6 + vec2(0.17, 0.43)).r * texture(noise_tex, dir.xz * 1.9).g;
		night_col += vec3(0.014, 0.018, 0.030) * mw_band * mw_tex * smoothstep(0.05, 0.35, dir.y);
		vec3 grid = dir * 900.0;
		vec3 cell = floor(grid);
		float h_star = hash3(cell);
		float star = step(0.9968, h_star) * smoothstep(0.32, 0.05, length(fract(grid) - 0.5));
		float twinkle = 0.6 + 0.4 * sin(TIME * 2.0 + hash3(cell + 7.0) * 40.0);
		vec3 star_tint = mix(vec3(1.0, 0.86, 0.72), vec3(0.82, 0.91, 1.0), hash3(cell + 19.0));
		night_col += star_tint * star * twinkle * 0.42 * smoothstep(0.0, 0.25, dir.y);
		float moon = smoothstep(0.99955, 0.9997, cos_moon);
		night_col += vec3(1.0, 0.97, 0.9) * moon * 2.6;
	}
	col = mix(col, night_col + col * 0.15, night_amount);

	// clouds: a cumulus layer plus high cirrus, projected on a curved dome
	if (dir.y > 0.0) {
		float t = 1.0 / (dir.y + 0.12);
		vec2 p = dir.xz * t * 0.09 + TIME * cloud_wind;
		float cov = cloud_coverage;
		float d = cloud_field(p, cov) * cloud_density;
		// light the cloud by marching a short distance toward the sun
		vec2 to_sun = normalize(sun_dir.xz + vec2(0.0001)) * 0.018;
		float shade = 0.0;
		int steps = AT_CUBEMAP_PASS ? 2 : 4;
		for (int i = 1; i <= steps; i++) {
			shade += cloud_field(p + to_sun * float(i), cov);
		}
		shade /= float(steps);
		float beer = exp(-shade * 2.4 * cloud_density);
		float powder = 1.0 - exp(-d * 4.0);
		vec3 sun_col = fex * sun_energy(sun_dir.y) * 0.0012 * sun_intensity / 18.0;
		float golden_hour = smoothstep(0.38, 0.04, sun_dir.y) * (1.0 - night_amount);
		sun_col = mix(sun_col, sun_col * vec3(1.25, 0.85, 0.58), golden_hour * 0.65);
		vec3 amb = atmosphere(vec3(0.0, 1.0, 0.0), sun_dir, fex) * 1.6 + vec3(0.01);
		float phase = (hg_phase(cos_sun, 0.65) * 0.75 + hg_phase(cos_sun, -0.25) * 0.25) * 3.2 + 0.55;
		vec3 lit = sun_col * beer * powder * phase * 2.25 + amb * (0.55 + 0.45 * (1.0 - d));
		lit = mix(lit, vec3(0.014, 0.017, 0.025) * (1.0 + beer), night_amount);
		float horizon_fade = smoothstep(0.0, 0.18, dir.y);
		float alpha = clamp(d * 1.25, 0.0, 1.0) * horizon_fade;
		// cirrus
		vec2 pc = dir.xz * t * 0.03 + TIME * cloud_wind * 1.8;
		float ci = texture(noise_tex, pc * vec2(1.0, 4.0)).g * texture(noise_tex, pc * 3.0).r;
		ci = smoothstep(0.28, 0.6, ci) * 0.35 * horizon_fade * (1.0 - alpha);
		col = mix(col, lit, alpha);
		col += (sun_col * 0.35 + amb * 0.6) * ci * (1.0 - night_amount * 0.9);
	}

	COLOR = col * exposure;
}
