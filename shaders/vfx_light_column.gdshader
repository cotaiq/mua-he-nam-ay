shader_type spatial;
// A soft column of healing light round the child: strongest low, thinning to nothing at
// the top, with slow vertical streaks rising through it. Open CylinderMesh: its
// side UV.y is 0 at the TOP and only reaches 0.5 at the bottom (the lower half
// of UV space is kept for the caps), so the height is rebuilt from it.
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled;
uniform vec4 tint : source_color = vec4(1.0, 0.8, 0.25, 1.0);
uniform vec4 tint2 : source_color = vec4(0.62, 1.0, 0.38, 1.0);
uniform float alpha = 1.0;
float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}
void fragment() {
	float h = 1.0 - clamp(UV.y * 2.0, 0.0, 1.0); // 0 bottom .. 1 top
	float col_i = floor(UV.x * 14.0);
	float speed = 0.25 + hash(vec2(col_i, 1.0)) * 0.35;
	float streak = smoothstep(0.55, 1.0, sin((h * 5.0 - TIME * speed * 3.0) + hash(vec2(col_i, 7.0)) * 6.28));
	float fine = 0.5 + 0.5 * sin(UV.x * 90.0 + hash(vec2(col_i, 3.0)) * 6.28);
	float fall = pow(1.0 - h, 1.6) * smoothstep(0.0, 0.08, h);
	float a = fall * (0.26 + 0.6 * streak * (0.5 + 0.5 * fine));
	vec3 c = mix(tint.rgb, tint2.rgb, smoothstep(0.1, 0.9, h)) * 1.05;
	ALBEDO = mix(c, vec3(1.0, 0.98, 0.85), streak * 0.5);
	// the face turned to the camera is nearly clear, the rim glows: a shaft of light that never hides the child
	float ndv = abs(dot(normalize(NORMAL), normalize(VIEW)));
	// soft at both ends: clear where we look straight in, and fading out at the
	// silhouette too, so it reads as a shaft of light and not a box
	float rimk = smoothstep(0.0, 0.45, ndv) * (0.25 + 0.75 * pow(1.0 - ndv, 1.2));
	ALPHA = clamp(a * alpha * rimk * 1.15, 0.0, 1.0);
}
