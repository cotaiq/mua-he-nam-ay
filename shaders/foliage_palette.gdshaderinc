// Many-coloured canopies (2026-10-04): most trees stay green, the rest turn
// yellow, orange, red (phượng, bàng in the dry season), violet (bằng lăng) or
// pink, like a mixed tropical hillside. `pick` is a 0..1 random per tree; a
// coloured crown still keeps some green cards (`mix_n`, a fine world noise), so
// it reads as leaves turning, not a painted ball.

float palette_hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

// The tree's target colour (linear), or vec4(0) for "stay green". .a = strength.
vec4 palette_pick(float pick) {
	if (pick < 0.66) {
		return vec4(0.0);
	}
	if (pick < 0.76) {
		return vec4(0.86, 0.66, 0.08, 0.85); // golden yellow
	}
	if (pick < 0.84) {
		return vec4(0.88, 0.36, 0.06, 0.85); // orange
	}
	if (pick < 0.89) {
		return vec4(0.72, 0.1, 0.05, 0.85); // red
	}
	if (pick < 0.94) {
		return vec4(0.46, 0.24, 0.66, 0.8); // violet (bằng lăng)
	}
	if (pick < 0.97) {
		return vec4(0.88, 0.42, 0.56, 0.75); // pink blossom
	}
	return vec4(0.56, 0.62, 0.16, 0.7); // yellow-green new leaves
}

// Recolours a lit leaf albedo `col` (from a green texture) towards the tree's
// palette colour, keeping the texture's light and shade.
vec3 palette_apply(vec3 col, float pick, float mix_n) {
	vec4 target = palette_pick(pick);
	if (target.a <= 0.0) {
		return col;
	}
	float l = dot(col, vec3(0.2126, 0.7152, 0.0722));
	vec3 tinted = target.rgb * l * 2.7;
	// a third of the cards stay green-ish (turning trees are never one flat colour)
	float k = target.a * smoothstep(0.28, 0.6, mix_n);
	return mix(col, tinted, k);
}
