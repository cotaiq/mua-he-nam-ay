shader_type spatial;
// Healing circle on the ground: two thin rings, a wheel of leaf outlines turning one way,
// an inner ring of ticks turning the other, a faint warm glow in the middle.
// The plane is 2x2 scaled to the circle radius.
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled;
uniform vec4 gold : source_color = vec4(1.0, 0.84, 0.38, 1.0);
uniform vec4 leaf : source_color = vec4(0.72, 1.0, 0.4, 1.0);
uniform float alpha = 1.0;
uniform float spin = 0.0;
uniform float petals = 8.0;
const float TWO_PI = 6.2831853;
float line(float r, float at, float w) {
	return exp(-pow((r - at) / w, 2.0));
}
void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float ang = atan(p.y, p.x);
	float a = 0.0;
	vec3 col = gold.rgb;
	// outer double ring
	a += line(r, 0.96, 0.022) * 1.0 + line(r, 0.89, 0.014) * 0.7;
	// 48 ticks between the rings, turning slowly
	float tk = fract((ang + spin * 0.4) / TWO_PI * 48.0);
	a += smoothstep(0.42, 0.5, tk) * (1.0 - smoothstep(0.5, 0.58, tk)) * step(0.905, r) * step(r, 0.955) * 0.7;
	// leaf wheel (outlines) turning the other way
	float la = ang - spin;
	float cell = TWO_PI / petals;
	float local = mod(la + cell * 0.5, cell) - cell * 0.5;
	float tpos = (r - 0.18) / 0.62; // 0..1 along the leaf
	float half_w = sin(clamp(tpos, 0.0, 1.0) * 3.14159) * 0.36 * (1.0 - 0.3 * tpos);
	float across = abs(local) * r;
	float inside = step(0.0, tpos) * step(tpos, 1.0);
	float outline = exp(-pow((across - half_w * 0.62) / 0.022, 2.0)) * inside;
	float fill = (1.0 - smoothstep(half_w * 0.62 - 0.03, half_w * 0.62, across)) * inside;
	float vein = exp(-pow(across / 0.014, 2.0)) * inside * 0.7;
	a += outline * 1.0 + fill * 0.22 + vein;
	col = mix(col, leaf.rgb, clamp(outline * 0.9 + fill * 0.6, 0.0, 1.0) * step(r, 0.82));
	// inner ring of runic dashes (turning with the leaves)
	float dash = fract((ang - spin * 1.7) / TWO_PI * 16.0);
	float dd = smoothstep(0.1, 0.2, dash) * (1.0 - smoothstep(0.5, 0.6, dash));
	a += dd * line(r, 0.115, 0.03) * 1.0 + line(r, 0.07, 0.012) * 0.9;
	// warm centre glow, soft
	a += exp(-r * r * 9.0) * 0.3;
	float rim = 1.0 - smoothstep(0.96, 1.0, r);
	ALBEDO = mix(col, vec3(1.0, 0.97, 0.85), clamp(a - 0.7, 0.0, 0.4));
	ALPHA = clamp(a * alpha * rim * 1.15, 0.0, 1.0);
}
