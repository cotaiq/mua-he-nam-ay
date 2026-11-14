shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx;
// Falling water sheet. UV.x across the fall (0..1), UV.y from the lip (0)
// to the pool (1). Streaks scroll downward and accelerate with fall height,
// the sheet thins into ragged strands at the sides and breaks into foam
// near the bottom.

uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform vec3 water_color : source_color = vec3(0.42, 0.66, 0.64);
uniform vec3 foam_color : source_color = vec3(0.93, 0.95, 0.95);
uniform float speed = 1.4;
uniform float height_m = 33.0;
uniform float width_m = 7.0;

void fragment() {
	float y = UV.y;
	float x = UV.x;
	// free-fall: distance travelled grows with time², so the texture is
	// stretched more and scrolls faster further down
	float fall = pow(y, 0.7);
	vec2 p1 = vec2(x * width_m * 0.35, fall * height_m * 0.05 - TIME * speed * 0.55);
	vec2 p2 = vec2(x * width_m * 0.9 + 0.37, fall * height_m * 0.11 - TIME * speed * 1.1);
	float streak = texture(noise_tex, p1 * vec2(1.0, 0.18)).r * 0.6 + texture(noise_tex, p2 * vec2(1.0, 0.25)).g * 0.4;
	float fine = texture(noise_tex, vec2(x * width_m * 2.4, fall * height_m * 0.3 - TIME * speed * 2.0)).b;
	// ragged edges and gaps between strands
	float edge = smoothstep(0.0, 0.28, x) * smoothstep(1.0, 0.72, x);
	float body = smoothstep(0.35, 0.7, streak + edge * 0.35 - (1.0 - edge) * 0.35);
	// soft lip: water curls over the edge instead of starting at a line
	body *= smoothstep(0.0, 0.035, y + fine * 0.02);
	// white water: aerated at the lip, heavy foam in the lower third
	float foam = smoothstep(0.7, 1.0, streak + fine * 0.3) * 0.55 + smoothstep(0.7, 1.0, y) * (0.4 + 0.6 * fine) + smoothstep(0.06, 0.0, y) * 0.3;
	foam = clamp(foam, 0.0, 1.0);
	vec3 col = mix(water_color, foam_color, foam);
	ALBEDO = col;
	ALPHA = clamp(body * (0.3 + 0.6 * foam), 0.0, 0.92);
	ROUGHNESS = mix(0.08, 0.6, foam);
	SPECULAR = 0.6;
	BACKLIGHT = col * 0.6;
	// sunlit spray glows slightly
	EMISSION = foam_color * foam * 0.08;
}
