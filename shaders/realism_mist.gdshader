shader_type fog;
// Low jungle mist round Hang Dơi (game/mountain/CaveJungle.gd): one fog
// volume over the jungle whose density hugs the mountain ground (read from
// the terrain's own height texture), thins out above it and away from the
// mouth, drifts in slow wisps, and is never inside the rock (so none of it
// fills the tunnel).

uniform sampler2D height_tex : filter_nearest, repeat_disable;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform vec2 grid_origin = vec2(-424.0, -441.0);
uniform float grid_n = 833.0;
uniform vec3 centre = vec3(0.0);
uniform vec2 radius = vec2(20.0, 44.0);
uniform float density = 0.04;
uniform float thickness = 1.1; // m: the mist's e-folding height over the ground
uniform vec3 mist_albedo : source_color = vec3(0.84, 0.9, 0.86);

float ground(vec2 xz) {
	vec2 g = xz - grid_origin;
	ivec2 c = ivec2(floor(g));
	vec2 f = fract(g);
	ivec2 hi = ivec2(int(grid_n) - 1);
	float h00 = texelFetch(height_tex, clamp(c, ivec2(0), hi), 0).r;
	float h10 = texelFetch(height_tex, clamp(c + ivec2(1, 0), ivec2(0), hi), 0).r;
	float h01 = texelFetch(height_tex, clamp(c + ivec2(0, 1), ivec2(0), hi), 0).r;
	float h11 = texelFetch(height_tex, clamp(c + ivec2(1, 1), ivec2(0), hi), 0).r;
	return mix(mix(h00, h10, f.x), mix(h01, h11, f.x), f.y);
}

void fog() {
	vec3 p = WORLD_POSITION;
	float above = p.y - ground(p.xz);
	float r = 1.0 - smoothstep(radius.x, radius.y, length(p.xz - centre.xz));
	if (above < -0.25 || r <= 0.0) {
		DENSITY = 0.0;
	} else {
		float layer = exp(-max(above, 0.0) / thickness);
		float n = texture(noise_tex, p.xz * 0.03 + TIME * vec2(0.005, 0.0032)).r * 0.6
			+ texture(noise_tex, p.xz * 0.09 - TIME * vec2(0.008, 0.0025) + p.y * 0.04).g * 0.4;
		n = smoothstep(0.32, 0.72, n);
		DENSITY = density * layer * r * (0.25 + 0.75 * n);
		ALBEDO = mist_albedo;
	}
}
