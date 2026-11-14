// Outer World Task 4: world flora variant of realism_plant.gdshader.
// Identical thin-vegetation shading, plus a per-MultiMesh-instance tint read
// from INSTANCE_CUSTOM.r (the scatter record's `tint` field). A separate
// file so realism_plant.gdshader (used by the core mountain zone, drawn
// without per-instance custom data) is untouched.
shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform vec3 base_color : source_color = vec3(0.3, 0.4, 0.2);
uniform float plant_height = 0.6;
uniform float plant_base = 0.0;
uniform float wind_strength = 0.12;
uniform float translucency = 0.55;
uniform float root_dark = 0.25;

varying float v_h;
varying vec3 v_world;
varying float v_tint; // INSTANCE_CUSTOM is vertex-stage only; carry it to fragment()

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float h = clamp((VERTEX.y - plant_base) / max(plant_height, 0.01), 0.0, 1.0);
	float gust = texture(noise_tex, wp.xz * 0.015 + TIME * vec2(0.02, 0.012)).r;
	vec2 sway = vec2(sin(TIME * 1.9 + wp.x * 0.6 + wp.z * 0.35), cos(TIME * 1.4 + wp.z * 0.5)) * (0.35 + gust * 1.3);
	// sway in object space so it scales with each instance's size
	VERTEX.xz += sway * wind_strength * h * h * plant_height;
	v_h = h;
	v_world = wp;
	v_tint = INSTANCE_CUSTOM.r;
}

void fragment() {
	float var = texture(noise_tex, v_world.xz * 0.09).g;
	vec3 col = base_color * (0.8 + 0.4 * var);
	col *= mix(0.82, 1.2, v_tint);
	col *= mix(1.0 - root_dark, 1.0, smoothstep(0.0, 0.7, v_h));
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
	ALBEDO = col;
	ROUGHNESS = 0.62;
	SPECULAR = 0.35;
	BACKLIGHT = col * translucency;
	AO = mix(0.75, 1.0, v_h);
}
